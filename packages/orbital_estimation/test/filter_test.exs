defmodule Orbital.Estimation.FilterTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Scenario
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
  alias Orbital.Estimation
  alias Orbital.Estimation.{Filter, Measurement, GNSS, Problem}
  alias Orbital.Foundation.Matrix
  alias Orbital.Astro.StateCovariance.ProcessNoise, as: Noise

  defmodule Drift do
    def prepare(_, _), do: {:ok, nil}
    def describe(_), do: %{}
    def acceleration(_, _, _, _, _), do: {0.0, 0.0, 0.0}
    def partials(_, _, _, _, _, []), do: {{0.0, 0.0, 0.0}, {0, 0, 0, 0, 0, 0, 0, 0, 0}, nil, []}
  end

  defmodule Count do
    def prepare({:biased, ts, y}, ctx) do
      with {:ok, m} <- prepare({ts, y}, ctx), do: {:ok, %{m | parameters: %{bias: 0.0}}}
    end

    def prepare({ts, y}, ctx) do
      epochs = Enum.map(ts, &Epoch.add(ctx.state.epoch, &1))

      {:ok,
       %Measurement{
         epochs: epochs,
         epoch: List.last(epochs),
         observed: [y],
         units: [:unit],
         frame: ctx.state.frame,
         type: :count,
         covariance: [[0.25]]
       }}
    end

    def evaluate(m, states, params) do
      weights =
        case m.epochs do
          [_] ->
            [1]

          [a, b] ->
            dt = Epoch.to_seconds(b) - Epoch.to_seconds(a)
            [-1 / dt, 1 / dt]
        end

      parts = Enum.zip_with(m.epochs, weights, fn t, w -> {t, [[w, 0, 0, 0, 0, 0]]} end)

      y =
        Enum.zip_with(m.epochs, weights, fn t, w -> w * elem(states[t].position_km, 0) end)
        |> Enum.sum()

      direct = if Map.has_key?(m.parameters, :bias), do: %{bias: [1]}, else: %{}

      {:ok,
       %{
         predicted: [y + Map.get(params, :bias, 0)],
         state_partials: parts,
         parameter_partials: direct
       }}
    end
  end

  defp scenario do
    st =
      StateVector.new!({6800, 0, 0}, {0, 7, 0}, Epoch.new!(0, :tai), Frame.earth_inertial_j2000())

    Scenario.new!(:arc, Spacecraft.new!(:sat, 100), st, duration_s: 100, output_step_s: 10)
  end

  @forces [{Drift, []}]
  test "correlated prior and tied correlated PV give the batch initial estimate after smoothing" do
    s = scenario()
    st = s.initial_state
    p = GNSS.noise(0.1, 0.002, 0.6)

    obs =
      for {t, dx} <- [{50, 0.002}, {10, 0.01}, {10, -0.003}, {70, 0.02}] do
        GNSS.pv(
          Epoch.add(st.epoch, t),
          st.frame,
          {6800 + dx, 7 * t, 0},
          {0.0001, 7, 0},
          GNSS.noise(0.02, 0.0004, -0.35)
        )
      end

    {:ok, b} =
      Estimation.estimate(s, @forces, obs,
        prior: %{mean: Problem.state_vector(st), covariance: p},
        editing: false
      )

    # Identical independent PV covariances give a stacked sufficient
    # statistic: average the two vectors and divide their covariance by two.
    [left, right] = Enum.slice(obs, 1, 2)

    stacked = %{
      left
      | value: Enum.zip_with(left.value, right.value, &((&1 + &2) / 2)),
        covariance: Enum.map(left.covariance, fn row -> Enum.map(row, &(&1 / 2)) end)
    }

    {:ok, one} = Filter.run(s, @forces, [stacked], covariance: p, editing: false)

    {:ok, ukf} =
      Filter.run(s, @forces, obs,
        covariance: p,
        smoother: true,
        method: :unscented,
        editing: false
      )

    # Compare composed backward conditionals against explicit subintervals.
    noisy = [
      covariance: p,
      smoother: true,
      editing: false,
      noise_step_s: 3,
      process_noise: {:snc, [frame: :inertial, psd: {1.0e-9, 2.0e-10, 1.0e-11}]}
    ]

    {:ok, linear} = Filter.run(s, @forces, obs, noisy)
    {:ok, sampled} = Filter.run(s, @forces, obs, [method: :unscented] ++ noisy)
    assert Orbital.Estimation.FilterReference.max_node_sigma(sampled, linear) < 1.0e-7

    for {a, b} <- Enum.zip(sampled.nodes, linear.nodes) do
      assert Orbital.Estimation.FilterReference.covariance_error(
               Filter.Result.covariance(a, :smoothed),
               Filter.Result.covariance(b, :smoothed)
             ) < 1.0e-8
    end

    for policy <- [:never, :every_update, {:deviation, 0.01, 0.001}] do
      {:ok, r} =
        Filter.run(s, @forces, obs,
          covariance: p,
          smoother: true,
          relinearize: policy,
          editing: false
        )

      for {u, e} <- Enum.zip(ukf.nodes, r.nodes), key <- [:filtered, :smoothed] do
        for {x, y} <- Enum.zip(u[key], e[key]), do: assert_in_delta(x, y, 3.0e-11)

        assert Orbital.Estimation.FilterReference.covariance_error(
                 Filter.Result.covariance(u, key),
                 Filter.Result.covariance(e, key)
               ) < 1.0e-9
      end

      tied = Enum.at(r.nodes, 1)

      assert Enum.max(Enum.map(Matrix.sub(tied.filtered, List.last(one.nodes).filtered), &abs/1)) <
               1.0e-11

      assert Orbital.Estimation.FilterReference.covariance_error(
               Filter.Result.covariance(tied),
               one.covariance
             ) <
               1.0e-12

      assert Filter.Result.covariance(r, :smoothed) == r.covariance

      refute Enum.any?(
               r.nodes,
               &(Map.has_key?(&1, :covariance) or Map.has_key?(&1, :smoothed_covariance))
             )

      first = hd(r.nodes)

      assert Enum.max(Enum.map(Matrix.sub(first.smoothed, Problem.state_vector(b.state)), &abs/1)) <
               1.0e-10

      assert Enum.map(r.residuals, & &1.index) == [1, 2, 0, 3]
      assert Enum.all?(r.residuals, &is_list(&1.smoothed))

      for {row, i} <-
            Enum.with_index(Orbital.Estimation.Filter.Result.covariance(first, :smoothed)),
          {v, j} <- Enum.with_index(row) do
        sigma = Matrix.diag(b.covariance)

        assert abs(v - Enum.at(Enum.at(b.covariance, i), j)) <
                 1.0e-9 * :math.sqrt(Enum.at(sigma, i) * Enum.at(sigma, j))
      end
    end
  end

  test "overlapping interval updates recover the jointly conditioned noisy trajectory" do
    s = scenario()
    z = [{Count, {[1, 4], 0.2}}, {Count, {[0, 3], 0.1}}, {Count, {[2], 6801}}]

    opts = [
      covariance: Matrix.identity(6),
      process_noise: {:snc, [frame: :inertial, psd: {1, 0, 0}]}
    ]

    {:ok, r} = Filter.run(s, @forces, z, opts)
    {:ok, u} = Filter.run(s, @forces, z, [method: :unscented] ++ opts)

    assert Orbital.Estimation.FilterReference.covariance_error(u.covariance, r.covariance) <
             1.0e-9

    assert_in_delta elem(u.state.position_km, 0), elem(r.state.position_km, 0), 2.0e-10
    # Exact Gaussian conditioning of [r(0),...,r(4),v(4)] in one solve.
    # Cov(r(s),r(t)) = 1 + st + min(s,t)^2 (3 max(s,t)-min(s,t))/6.
    assert_in_delta elem(r.state.position_km, 0) - 6800, 3_390_107 / 2_782_935, 1.0e-11
    assert_in_delta elem(r.state.velocity_km_s, 0), 132_577 / 927_645, 1.0e-12
    assert_in_delta hd(hd(r.covariance)), 2_544_967 / 1_669_761, 1.0e-12
    assert_in_delta Enum.at(hd(r.covariance), 3), 506_192 / 556_587, 1.0e-12
    assert_in_delta Enum.at(Enum.at(r.covariance, 3), 3), 224_455 / 185_529, 1.0e-12

    assert {:error, :multi_epoch_smoothing_unsupported} =
             Filter.run(s, @forces, z, [smoother: true] ++ opts)
  end

  test "the sigma set after clone expiry matches a restart from its physical marginal" do
    s = %{scenario() | duration_s: 1800}
    forces = [{Orbital.Astro.Propagators.Numerical.Gravity, []}]
    final = Epoch.add(s.initial_state.epoch, 1800)
    obs = [{Count, {[0, 600], 0}}]
    opts = [method: :unscented, covariance: GNSS.noise(10, 0.01), editing: false]
    {:ok, first} = Filter.run(s, forces, obs, opts)
    {:ok, whole} = Filter.run(s, forces, obs, [output_epochs: [final]] ++ opts)

    {:ok, next} =
      Filter.run(%{s | initial_state: first.state}, forces, [],
        method: :unscented,
        covariance: first.covariance,
        output_epochs: [final]
      )

    assert Orbital.Estimation.FilterReference.covariance_error(whole.covariance, next.covariance) <
             1.0e-9
  end

  test "substep smoothing preserves a drifting bias and its state cross covariance" do
    s = scenario()
    z = for t <- [0, 30, 75], do: {Count, {:biased, [t], 6801.0}}

    opts = [
      covariance: Matrix.identity(7),
      parameter_noise: %{bias: {:random_walk, 0.001}},
      noise_step_s: 5,
      smoother: true
    ]

    {:ok, e} = Filter.run(s, @forces, z, opts)
    {:ok, u} = Filter.run(s, @forces, z, [method: :unscented] ++ opts)
    assert Orbital.Estimation.FilterReference.max_node_sigma(u, e) < 1.0e-8

    for {left, right} <- Enum.zip(u.nodes, e.nodes) do
      assert Orbital.Estimation.FilterReference.covariance_error(
               Filter.Result.covariance(left, :smoothed),
               Filter.Result.covariance(right, :smoothed)
             ) < 1.0e-9
    end
  end

  test "RIC rotates accelerations and continuous parameter diffusion includes cross covariance" do
    f = Matrix.identity(8) |> List.update_at(0, &List.replace_at(&1, 6, 6.0))
    {:ok, g} = Noise.factor({:ric, [1, 2, 4], [1, 0.5]}, 3, {{0, 10, 0}, {0, 0, 1}}, f)
    q = Matrix.covariance(g)
    # Radial = +y, along-track = +z, normal = +x. dx/dt = 2p.
    Enum.zip_with(Enum.take(Matrix.diag(q), 3), [72, 9, 18], fn x, y ->
      assert_in_delta x, y, 1.0e-12
    end)

    Enum.zip_with(Enum.drop(Matrix.diag(q), 3), [12, 3, 6, 3, 1.5], fn x, y ->
      assert_in_delta x, y, 1.0e-12
    end)

    assert_in_delta Enum.at(hd(q), 6), 9, 1.0e-12
    assert_in_delta Enum.at(hd(q), 3), 18, 1.0e-12
  end

  test "gates the full innovation, records disabled observations and supports final-only states" do
    s = scenario()
    st = s.initial_state
    o = GNSS.position(st.epoch, st.frame, {6801, 0, 0}, GNSS.noise(0.01))
    target = Epoch.add(st.epoch, 90, 1)
    z = [o, %{o | value: [7800, 0, 0]}, %{o | enabled: false}]

    {:ok, r} =
      Filter.run(s, @forces, z,
        covariance: Matrix.identity(6),
        history: false,
        output_epochs: [target]
      )

    assert [%{epoch: ^target}] = r.nodes

    assert {:error, :invalid_estimation_problem} =
             Filter.run(s, @forces, z,
               covariance: Matrix.identity(6),
               output_epochs: [Epoch.add(st.epoch, 90), target]
             )

    assert r.counts == %{accepted: 1, edited: 1, disabled: 1}
    assert r.residuals == []
    assert Filter.Result.covariance(r, :smoothed) == nil
    {:ok, full} = Filter.run(s, @forces, z, covariance: Matrix.identity(6))
    assert full.statistics == r.statistics
    assert_in_delta hd(full.residuals).mahalanobis_squared, 1 / 1.0001, 1.0e-12

    assert {:error, :invalid_covariance} =
             Filter.run(s, @forces, z, covariance: Matrix.diagonal([0, 1, 1, 1, 1, 1]))

    assert {:error, :invalid_process_noise} =
             Filter.run(s, @forces, z,
               covariance: Matrix.identity(6),
               parameter_noise: %{missing: :constant}
             )
  end
end
