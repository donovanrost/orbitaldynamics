defmodule Orbital.Estimation.FilterConsistencyTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Scenario, Propagators.Numerical, EarthOrientation.Timeline, FrameTransform}
  alias Orbital.Estimation.{Filter, GNSS, Station, Problem}
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation.Filter.Algebra
  alias Orbital.Foundation.{Epoch, Frame, StateVector, Spacecraft, SurfaceSite}

  alias Orbital.Estimation.FilterReference, as: Ref
  @forces [{Numerical.Gravity, [degree: 2]}]
  @integrator {Numerical.DOP853, [max_step_s: 30, rel: 1.0e-13]}
  @dt 60
  @q 1.0e-12
  defp scenario(regime) do
    r = if regime == :leo, do: 6800, else: 42164
    epoch = Epoch.new!(830_000_000.0, :utc)
    frame = Frame.earth_inertial_j2000()
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, epoch, Timeline.nominal())

    st =
      StateVector.new!(
        FrameTransform.position(tr, {r, 0, 0}),
        FrameTransform.position(tr, {0, :math.sqrt(398_600.4418 / r), 0}),
        epoch,
        frame
      )

    Scenario.new!(:arc, Spacecraft.new!(:sat, 100), st, duration_s: 3 * @dt, output_step_s: @dt)
  end

  defp perturb(st, noise) do
    [x, y, z, vx, vy, vz] = Matrix.plus(Problem.state_vector(st), noise)
    %{st | position_km: {x, y, z}, velocity_km_s: {vx, vy, vz}}
  end

  defp draw_drift do
    axes =
      for _ <- 1..3 do
        a = :rand.normal()
        b = :rand.normal()

        [
          :math.sqrt(@q * @dt ** 3 / 3) * a,
          :math.sqrt(@q * @dt) * (:math.sqrt(3) / 2 * a + b / 2)
        ]
      end

    axes |> Matrix.transpose() |> List.flatten()
  end

  defp observation(:leo, s, _) do
    z =
      perturb(s, Enum.map([0.003, 0.003, 0.003, 1.5e-5, 1.5e-5, 1.5e-5], &(&1 * :rand.normal())))

    GNSS.pv(s.epoch, s.frame, z.position_km, z.velocity_km_s, GNSS.noise(0.003, 1.5e-5))
  end

  defp observation(:geo, s, scenario) do
    site = SurfaceSite.new!("station", 3, 5)
    o = Station.new(:range, site, s.epoch, [0], [[0.003 ** 2]], path: :two_way, scaling: :half)

    ctx = %{
      state: s,
      central_body: scenario.central_body,
      time_options: [],
      frame_policy: Timeline.nominal()
    }

    {:ok, m} = Station.prepare(o, ctx)
    {:ok, e} = Station.evaluate(m, %{s.epoch => s}, %{})
    %{o | observed: [hd(e.predicted) + 0.003 * :rand.normal()]}
  end

  test "ensemble NEES and NIS at fixed epochs with discrete process noise" do
    for method <- [:extended, :unscented] do
      :rand.seed(:exsss, {317, 419, 151})

      for regime <- [:leo, :geo] do
        s = scenario(regime)
        sig = [0.01, 0.01, 0.01, 1.0e-4, 1.0e-4, 1.0e-4]
        cov = Matrix.diagonal(Enum.map(sig, &(&1 * &1)))

        trials =
          for _ <- 1..1000 do
            truth = perturb(s.initial_state, Enum.map(sig, &(&1 * :rand.normal())))

            {pairs, _} =
              Enum.map_reduce(1..3, truth, fn _, st ->
                {:ok, t} =
                  Numerical.propagate(
                    %{s | initial_state: st, duration_s: @dt},
                    @forces,
                    @integrator
                  )

                truth = perturb(List.last(t.states), draw_drift())
                {{truth, observation(regime, truth, s)}, truth}
              end)

            {states, obs} = Enum.unzip(pairs)

            {:ok, r} =
              Filter.run(s, @forces, obs,
                method: method,
                covariance: cov,
                process_noise: {:snc, [frame: :inertial, psd: {@q, @q, @q}]},
                integrator: @integrator,
                frame_policy: Timeline.nominal(),
                editing: false
              )

            nees =
              Enum.zip_with(states, tl(r.nodes), fn truth, n ->
                l = n.covariance_factor
                w = Matrix.forward(l, Matrix.sub(n.filtered, Problem.state_vector(truth)))
                Matrix.dot(w, w)
              end)

            [hd(nees), List.last(nees), Enum.at(r.residuals, 1).mahalanobis_squared]
          end

        [early, last, nis] = trials |> Matrix.transpose() |> Enum.map(&(Enum.sum(&1) / 1000))

        if System.get_env("OD_METRICS"),
          do: IO.inspect({method, regime, early, last, nis}, label: "ensemble means")

        assert early > 5.787197 and early < 6.216592
        assert last > 5.787197 and last < 6.216592

        if regime == :geo,
          do: assert(nis > 0.914257 and nis < 1.089531),
          else: assert(nis > 5.787197 and nis < 6.216592)
      end
    end
  end

  test "Joseph conditioning against a square-root information solve" do
    for regime <- [:geo, :leo] do
      s = scenario(regime)
      epoch = s.initial_state.epoch

      {f, h, r} =
        if regime == :geo do
          gap = 43200

          {:ok, arc} =
            Numerical.propagate_variational_at(%{s | duration_s: gap}, @forces, @integrator, [gap])

          [st] = arc.trajectory.states
          site = SurfaceSite.new!("station", 3, 5)

          obs =
            Station.new(:range, site, Epoch.shift(epoch, gap), [0], [[1.0e-12]],
              path: :two_way,
              scaling: :half
            )

          ctx = %{
            state: st,
            central_body: s.central_body,
            time_options: [],
            frame_policy: Timeline.nominal()
          }

          {:ok, m} = Station.prepare(obs, ctx)
          {:ok, e} = Station.evaluate(m, %{st.epoch => st}, %{})
          [{_, h}] = e.state_partials
          {Enum.chunk_every(hd(arc.stm), 6), h, obs.covariance}
        else
          {Matrix.identity(6), Enum.take(Matrix.identity(6), 3), GNSS.noise(1.0e-5)}
        end

      sig = [10, 10, 10, 0.01, 0.01, 0.01]
      prior = Matrix.sandwich(f, Matrix.diagonal(Enum.map(sig, &(&1 * &1))))

      {:ok, _, joseph, :accepted, s, lower, _} =
        joseph(Matrix.zeros(6), prior, h, Matrix.zeros(length(h)), r, sig, nil)

      gain = Ref.right_spd(Matrix.multiply(prior, Matrix.transpose(h)), lower)
      subtractive = Ref.sub(prior, Matrix.sandwich(gain, s))
      # Square-root information in dimensionless prior coordinates. Transport
      # the triangular solves before forming the physical posterior covariance.
      phi = Enum.map(f, &Matrix.times(&1, sig))
      {:ok, lr} = Matrix.cholesky(r, length(h))
      rows = Matrix.identity(6) ++ Matrix.whiten(lr, Matrix.multiply(h, phi))

      root =
        Enum.reduce(rows, Orbital.Foundation.SquareRoot.new(6), fn row, root ->
          Orbital.Foundation.SquareRoot.add(root, row ++ [0])
        end)

      {:ok, _, _, upper} = Orbital.Foundation.SquareRoot.solution(root)

      lower =
        upper
        |> Enum.with_index(fn row, i -> Matrix.zeros(i) ++ row end)
        |> Matrix.transpose()
        |> Enum.with_index(fn row, i -> Enum.take(row, i + 1) end)

      factor = Enum.map(phi, &Matrix.forward(lower, &1))
      oracle = Matrix.multiply(factor, Matrix.transpose(factor))
      err = &Ref.covariance_error(&1, oracle)
      root_prior = Orbital.Foundation.SquareRoot.lower_factor(phi)

      {:ok, _, root, :accepted, _, _, _} =
        Algebra.update(Matrix.zeros(6), root_prior, h, Matrix.zeros(length(h)), lr, nil)

      post = Matrix.covariance(root)
      assert Enum.all?(Matrix.diag(root), &(&1 > 0))
      assert err.(post) < 1.0e-6

      alias Orbital.Estimation.Filter.Sigma
      w = Sigma.weights(root_prior, %{alpha: 0.5, beta: 2, kappa: 0})
      mapped = for point <- Sigma.points(Matrix.zeros(6), root_prior, w), do: Matrix.mv(h, point)
      {_, projected, extra} = Sigma.moments(mapped, w)

      {:ok, _, ukf, :accepted, _, _, _} =
        Algebra.update_projected(
          Matrix.zeros(6),
          root_prior,
          projected,
          Matrix.zeros(length(h)),
          Matrix.join(Matrix.expand(lr), extra),
          nil
        )

      assert err.(Matrix.covariance(ukf)) < 1.0e-6

      if regime == :geo do
        # Additional independent ranges along the same line of sight. In
        # factor coordinates the posterior line-of-sight variance is R/k.
        repeat =
          Enum.reduce(2..4, root, fn _, g ->
            {:ok, _, next, :accepted, _, _, _} =
              Algebra.update(Matrix.zeros(6), g, h, [0], lr, nil)

            next
          end)

        [response] = Matrix.multiply(h, repeat)
        assert_in_delta Matrix.dot(response, response), 2.5e-13, 1.0e-18

        dense =
          Enum.reduce_while(2..4, {:ok, joseph}, fn i, {:ok, p} ->
            case joseph(Matrix.zeros(6), p, h, [0], r, sig, nil) do
              {:ok, _, p, _, _, _, _} -> {:cont, {:ok, p}}
              {:error, reason} -> {:halt, {:failed, i, reason}}
            end
          end)

        if System.get_env("OD_METRICS"),
          do:
            IO.inspect(
              case dense do
                {:ok, p} -> Matrix.sandwich(h, p)
                err -> err
              end,
              label: "repeated Joseph ranges"
            )
      end

      if System.get_env("OD_METRICS") do
        IO.inspect({regime, err.(subtractive), err.(joseph)}, label: "conditioning")

        IO.puts(
          "conditioning matrices " <>
            Atom.to_string(regime) <>
            " " <> JSON.encode!([subtractive, joseph, oracle, post, root])
        )
      end
    end
  end

  test "GEO SNC converges under subdivision across a twelve-hour gap" do
    s = %{scenario(:geo) | duration_s: 43200}
    epoch = Epoch.shift(s.initial_state.epoch, 43200)

    opts = [
      covariance: Matrix.diagonal(List.duplicate(1.0e-20, 6)),
      output_epochs: [epoch],
      process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 2.0e-12, 4.0e-12}]},
      integrator: @integrator
    ]

    [coarse, medium, fine] =
      for step <- [600, 60, 15] do
        {:ok, r} = Filter.run(s, @forces, [], [noise_step_s: step] ++ opts)
        r.covariance
      end

    # A metre in position and a micrometre/s in velocity keep curvature
    # negligible while separating the sigma trajectories above integration noise.
    tight = Keyword.put(opts, :covariance, GNSS.noise(0.001, 1.0e-9))
    {:ok, extended} = Filter.run(s, @forces, [], [noise_step_s: 60] ++ tight)
    {:ok, unscented} = Filter.run(s, @forces, [], [method: :unscented, noise_step_s: 60] ++ tight)
    error = Ref.covariance_error(unscented.covariance, extended.covariance)
    if System.get_env("OD_METRICS"), do: IO.inspect(error, label: "sigma noise transport")
    assert error < 0.001

    [uc, um, uf] =
      for step <- [600, 60, 15] do
        {us, {:ok, r}} =
          :timer.tc(fn ->
            Filter.run(s, @forces, [], [method: :unscented, noise_step_s: step] ++ opts)
          end)

        if System.get_env("OD_METRICS"),
          do: IO.inspect({step, us}, label: "GEO noise grid UKF time")

        r.covariance
      end

    assert Ref.covariance_error(um, medium) < 0.001
    assert Ref.covariance_error(um, uf) < 0.001
    assert Ref.covariance_error(um, uf) < Ref.covariance_error(uc, uf) / 10

    err = &Ref.covariance_error(&1, fine)

    if System.get_env("OD_METRICS"),
      do: IO.inspect({err.(coarse), err.(medium)}, label: "GEO noise grid")

    assert err.(medium) < 0.001 and err.(medium) < err.(coarse) / 10
  end

  test "long-gap nonlinear prediction resolves curvature and conditions a millimetre range" do
    s = %{scenario(:geo) | duration_s: 43200}
    stop = Epoch.shift(s.initial_state.epoch, 43200)

    opts = [
      method: :unscented,
      covariance: GNSS.noise(10.0, 0.01),
      output_epochs: [stop],
      frame_policy: Timeline.nominal(),
      editing: false
    ]

    {:ok, base} = Filter.run(s, @forces, [], [integrator: @integrator] ++ opts)

    tight =
      {Numerical.DOP853,
       [max_step_s: 13, rel: 2.0e-14, abs_position_km: 1.0e-11, abs_velocity_km_s: 1.0e-14]}

    {:ok, reference} = Filter.run(s, @forces, [], [integrator: tight] ++ opts)
    error = Ref.covariance_error(base.covariance, reference.covariance)

    if System.get_env("OD_METRICS"),
      do: IO.inspect(error, label: "integration noise normalized covariance")

    assert error < 1.0e-7

    z =
      Station.new(:range, SurfaceSite.new!("station", 3, 5), stop, [0], [[1.0e-12]],
        path: :two_way,
        scaling: :half
      )

    {:ok, m} =
      Station.prepare(z, %{
        state: base.state,
        central_body: s.central_body,
        frame_policy: Timeline.nominal(),
        time_options: []
      })

    {:ok, e} = Station.evaluate(m, %{stop => base.state}, %{})
    {:ok, r} = Filter.run(s, @forces, [%{z | observed: e.predicted}], opts)
    assert r.counts == %{accepted: 1}

    for row <- r.covariance_factor do
      assert Enum.all?(row, &Orbital.Foundation.Arguments.finite_number?/1)
      assert List.last(row) > 0
    end
  end

  test "day-long radial forecast reproduces the radial bias in independent LEO truth draws" do
    epoch = Epoch.new!(830_000_000.0, :utc)

    st =
      StateVector.new!(
        {6800, 0, 0},
        {0, :math.sqrt(398_600.4418 / 6800), 0},
        epoch,
        Frame.earth_inertial_j2000()
      )

    s =
      Scenario.new!(:leo, Spacecraft.new!(:sat, 100), st, duration_s: 86400, output_step_s: 86400)

    opts = [covariance: GNSS.noise(1, 0.001), output_epochs: [Epoch.shift(epoch, 86400)]]
    forces = [{Numerical.Gravity, [degree: 0]}]
    {:ok, extended} = Filter.run(s, forces, [], opts)
    {:ok, unscented} = Filter.run(s, forces, [], [method: :unscented] ++ opts)
    nominal = Tuple.to_list(extended.state.position_km)

    radial =
      Matrix.dot(Tuple.to_list(unscented.state.position_km), nominal) /
        :math.sqrt(Matrix.dot(nominal, nominal))

    # The 500-draw benchmark gives a standard error of 0.75 km.
    assert_in_delta radial, 6788.74, 2.25
  end

  defp joseph(x, p, h, r, noise, scales, threshold) do
    inv = Ref.reciprocal(scales)
    ps = Ref.scale(p, inv, inv)
    hs = Enum.map(h, &Matrix.times(&1, scales))
    cross = Matrix.multiply(ps, Matrix.transpose(hs))
    s = Ref.symmetric(Ref.add(Matrix.multiply(hs, cross), noise))

    with {:ok, l} <- Matrix.cholesky(s, length(r)) do
      white = Matrix.forward(l, r)
      nis = Matrix.dot(white, white)

      if threshold != nil and nis > threshold do
        {:ok, x, p, :edited, s, l, nis}
      else
        gain = Ref.right_spd(cross, l)
        a = Ref.sub(Matrix.identity(length(x)), Matrix.multiply(gain, hs))

        post =
          Ref.symmetric(Ref.add(Matrix.sandwich(a, ps), Matrix.sandwich(gain, noise)))

        {:ok, Matrix.plus(x, Matrix.times(Matrix.mv(gain, r), scales)),
         Ref.scale(post, scales, scales), :accepted, s, l, nis}
      end
    end
  end
end
