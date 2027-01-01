defmodule Orbital.Estimation.StationFitTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Timeline, FrameTransform, Propagators.Numerical, Scenario}
  alias Orbital.Estimation.{Problem, Station, Tdm}
  alias Orbital.Foundation.Matrix
  alias Orbital.Estimation
  alias Orbital.Ccsds.Tdm, as: Codec
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, SurfaceSite, Vector3}
  @forces [{Numerical.Gravity, [degree: 2]}]
  @integrator {Numerical.DOP853, [rel: 1.0e-13, max_step_s: 30.0]}

  def arc(regime) do
    {radius, step, sites} =
      case regime do
        :leo -> {6900, 20, [{-3, -3}, {1, 4}, {4, 2}]}
        :geo -> {42164, 300, [{-22, -15}, {35, 12}]}
      end

    sites =
      Enum.with_index(sites, fn {lat, lon}, i -> SurfaceSite.new!("station#{i}", lat, lon) end)

    t = Epoch.new!(830_000_000.0, :utc)
    frame = Frame.earth_inertial_j2000()
    policy = Timeline.nominal()
    {:ok, tr} = FrameTransform.prepare(Frame.itrf(), frame, t, policy)
    speed = :math.sqrt(398_600.4418 / radius)
    p = FrameTransform.position(tr, {radius, 0, 0})
    v = FrameTransform.position(tr, {0, 0.99 * speed, 0.14106736 * speed})
    st = StateVector.new!(p, v, t, frame)

    s =
      Scenario.new!(:arc, Spacecraft.new!(:sat, 300), st,
        duration_s: step * 10,
        output_step_s: step
      )

    ctx = %{state: st, frame_policy: policy, time_options: [], central_body: s.central_body}
    times = for i <- 1..10, off <- [-2, 0], do: i * step + off
    {:ok, truth} = Numerical.propagate_variational_at(s, @forces, @integrator, times)
    states = Map.new(truth.trajectory.states, &{&1.epoch, &1})

    z =
      for i <- 1..10,
          site <- sites,
          kind <- if(regime == :leo, do: [:range, :integrated_rate, :azel], else: [:range, :azel]) do
        sigmas =
          case kind do
            :range -> [0.005]
            :integrated_rate -> [0.00002]
            :azel -> [1.0e-5, 1.0e-5]
          end

        cov =
          Enum.with_index(sigmas, fn sigma, j ->
            List.replace_at(List.duplicate(0, length(sigmas)), j, sigma * sigma)
          end)

        o =
          Station.new(
            kind,
            site,
            Epoch.add(t, i * step),
            List.duplicate(0, length(sigmas)),
            cov,
            path: :two_way,
            scaling: :half,
            interval: 2
          )

        {:ok, m} = Station.prepare(o, ctx)
        {:ok, r} = Station.evaluate(m, states, %{})
        %{o | observed: r.predicted}
      end

    {s, z, policy}
  end

  test "mixed and terminal iterations agree with the recorded ground factorization" do
    alias Orbital.Estimation.FitReplay
    rows = arc(:leo) |> FitReplay.cases() |> Enum.flat_map(&FitReplay.capture/1)
    expected = File.stream!("test/fixtures/fit_arc.txt") |> Enum.map(&String.trim/1)
    assert length(rows) == length(expected)

    for {row, reference} <- Enum.zip(rows, expected) do
      values = String.split(row)
      words = String.split(reference)
      assert length(values) == length(words)

      for {a, b} <- Enum.zip(values, words), a != b do
        <<x::float-64>> = Base.decode16!(a)
        <<y::float-64>> = Base.decode16!(b)
        assert_in_delta x, y, 2.0e-8 * max(1, abs(y))
      end
    end
  end

  test "edited terrestrial and TDM fit with drag and range bias matches the ground loop bit for bit" do
    alias Orbital.Estimation.{FitReplay, FrozenFit}
    alias Orbital.Astro.ForceModels.AtmosphericDrag

    arc = {_, [range, rate | _], policy} = arc(:leo)
    [_, {:terminal, trial, fixes, _}] = FitReplay.cases(arc)
    s = %{trial | spacecraft: Spacecraft.new!(:sat, 300, area_m2: 1, drag_coefficient: 2)}
    site = range.site
    t = Orbital.Ccsds.Epoch.format(range.epoch)

    segment = %Codec.Segment{
      metadata: %{
        "TIME_SYSTEM" => "UTC",
        "PARTICIPANT_1" => site.id,
        "PARTICIPANT_2" => "SAT",
        "MODE" => "SEQUENTIAL",
        "PATH" => "1,2,1",
        "RANGE_UNITS" => "km",
        "INTEGRATION_INTERVAL" => 2,
        "INTEGRATION_REF" => "END"
      },
      observations: [
        {"RANGE", t, hd(range.observed) + 0.002},
        {"DOPPLER_INTEGRATED", t, hd(rate.observed)}
      ]
    }

    {:ok, [distance, interval]} =
      Tdm.measurements(segment, %{site.id => site},
        spacecraft: "SAT",
        scaling: :half,
        noise: %{range: 0.005, integrated_rate: 0.00002}
      )

    assert interval.kind == :integrated_rate
    biased = %{distance | biases: [{:bias, 0}]}
    outlier = %{distance | observed: [hd(range.observed) + 1], covariance: [[0.001]]}
    rows = [biased, interval | fixes] ++ [outlier]
    cd = {:force, 1, :drag_coefficient}

    prior = %{
      mean: Problem.state_vector(s.initial_state) ++ [2, 0],
      covariance: Matrix.diagonal([1, 1, 1, 1.0e-6, 1.0e-6, 1.0e-6, 0.25, 0.0004])
    }

    opts = [
      frame_policy: policy,
      force_parameters: [cd],
      prior: prior,
      output_epochs: [range.epoch, List.last(fixes).epoch]
    ]

    forces = @forces ++ [{AtmosphericDrag, []}]
    {:ok, expected} = FrozenFit.estimate(s, forces, rows, opts)
    {:ok, actual} = Estimation.estimate(s, forces, rows, opts)
    assert actual.parameter_order == [cd, :bias]
    assert map_size(actual.mapped_covariances) == 2
    assert List.last(actual.residuals).status == :edited
    assert Enum.all?(Enum.drop(actual.residuals, -1), &(&1.status == :accepted))

    assert :erlang.term_to_binary(actual, [:deterministic]) ==
             :erlang.term_to_binary(expected, [:deterministic])
  end

  defp estimate(s, z, p) do
    trial = %{
      s
      | initial_state: %{
          s.initial_state
          | position_km: Vector3.add(s.initial_state.position_km, {0.4, -0.6, 0.2}),
            velocity_km_s: Vector3.add(s.initial_state.velocity_km_s, {0.0001, 0.0002, -0.0003})
        }
    }

    {:ok, r} =
      Estimation.estimate(trial, @forces, z,
        editing: false,
        frame_policy: p,
        integrator: @integrator,
        profile: true
      )

    assert r.termination == :converged
    r
  end

  test "ramped coherent tracking at three sites recovers the epoch state" do
    {s, _, policy} = arc(:leo)
    t = s.initial_state.epoch

    ctx = %{
      state: s.initial_state,
      frame_policy: policy,
      time_options: [],
      central_body: s.central_body
    }

    times = for i <- 1..10, off <- [-2, 0], do: i * 20 + off
    {:ok, truth} = Numerical.propagate_variational_at(s, @forces, @integrator, times)
    states = Map.new(truth.trajectory.states, &{&1.epoch, &1})
    tx = SurfaceSite.new!(:a, 0, 0)
    sites = [tx, SurfaceSite.new!(:b, 8, 11), SurfaceSite.new!(:c, -7, 12)]
    {:ok, profile} = Station.Frequency.new([{t, 2.1e9}], [{t, 1000}])

    :rand.seed(:exsss, {210, 42, 69})

    rows =
      for i <- 1..10, site <- sites, kind <- [:range, :integrated_frequency] do
        sigma = if kind == :range, do: 0.001, else: 0.05

        o =
          Station.new(kind, site, Epoch.add(t, i * 20), 0, [[sigma * sigma]],
            interval: 2,
            path: if(tx == site, do: :two_way, else: :three_way),
            transmitter: if(tx != site, do: tx),
            scaling: if(kind == :range, do: :round_trip),
            uplink_hz: profile,
            turnaround: {240, 221},
            ionosphere: %{uplink: {:stec, 80}, downlink: {:stec, 50}}
          )

        {:ok, m} = Station.prepare(o, ctx)
        {:ok, r} = Station.evaluate(m, states, %{})
        %{o | observed: [hd(r.predicted) + sigma * :rand.normal()]}
      end

    {us, fit} = :timer.tc(fn -> estimate(s, rows, policy) end)
    if System.get_env("OD_METRICS"), do: IO.inspect(us, label: "three-site fit us")

    max_sigma = fn result ->
      delta =
        Matrix.sub(Problem.state_vector(result.state), Problem.state_vector(s.initial_state))

      Enum.zip_with(delta, Matrix.diag(result.covariance), fn x, var ->
        abs(x) / :math.sqrt(var)
      end)
      |> Enum.max()
    end

    uncalibrated = estimate(s, Enum.map(rows, &%{&1 | ionosphere: nil}), policy)
    calibrated_error = max_sigma.(fit)
    uncalibrated_error = max_sigma.(uncalibrated)

    if System.get_env("OD_METRICS"),
      do:
        IO.inspect({calibrated_error, uncalibrated_error}, label: "max component error in sigma")

    assert calibrated_error < 3
    assert uncalibrated_error > 5

    {:ok, filter} =
      Orbital.Estimation.Filter.run(s, @forces, rows,
        frame_policy: policy,
        integrator: @integrator,
        covariance: Orbital.Estimation.GNSS.noise(0.1, 0.001)
      )

    assert Enum.all?(filter.residuals, &(&1.status == :accepted))
  end

  test "fixed-seed LEO and GEO ground fits recover the epoch state at their stated covariance",
       ctx do
    :rand.seed(:exsss, {210, 42, 69})

    for regime <- [:leo, :geo] do
      {s, z, p} = arc(regime)
      n = 30

      trials =
        for _ <- 1..n do
          noisy =
            Enum.map(z, fn o ->
              obs =
                Enum.zip_with(o.observed, Matrix.diag(o.covariance), fn y, var ->
                  y + :math.sqrt(var) * :rand.normal()
                end)

              %{o | observed: obs}
            end)

          r = estimate(s, noisy, p)
          delta = Matrix.sub(Problem.state_vector(r.state), Problem.state_vector(s.initial_state))
          {:ok, l} = Matrix.cholesky(r.covariance, 6)
          w = Matrix.forward(l, delta)
          Matrix.dot(w, w)
        end

      mean = Enum.sum(trials) / n
      if System.get_env("OD_METRICS"), do: IO.inspect({regime, mean}, label: "mean station NEES")
      # Central 99% interval for the sum of 30 independent six-dimensional NEES.
      assert mean > 4.49 and mean < 7.76, "#{ctx.test}: #{regime} mean NEES #{mean}"
    end
  end

  test "LEO integrated Doppler works with point measurements and process noise" do
    {s, z, policy} = arc(:leo)

    opts = [
      covariance: Orbital.Estimation.GNSS.noise(0.1, 0.001),
      frame_policy: policy,
      integrator: @integrator,
      process_noise: {:snc, [frame: :ric, psd: {1.0e-13, 1.0e-12, 1.0e-13}]}
    ]

    {:ok, r} = Orbital.Estimation.Filter.run(s, @forces, z, opts)
    counts = Enum.filter(r.residuals, &(&1.type == :integrated_rate))
    assert length(counts) == 30
    assert Enum.all?(counts, &(&1.status == :accepted and is_list(&1.postfit)))
  end

  test "mixed GEO station fit with range bias agrees with the default and classical smoothers" do
    {s, z, policy} = arc(:geo)

    z =
      Enum.map(z, fn o ->
        if o.kind == :range,
          do: %{o | biases: [{:bias, 0.0}], observed: [hd(o.observed) + 0.002]},
          else: o
      end)

    cov =
      Matrix.diagonal([0.1, 0.1, 0.1, 1.0e-8, 1.0e-8, 1.0e-8, 0.0004])

    opts = [editing: false, frame_policy: policy, integrator: @integrator]

    {:ok, b} =
      Estimation.estimate(
        s,
        @forces,
        z,
        [prior: %{mean: Problem.state_vector(s.initial_state) ++ [0], covariance: cov}] ++ opts
      )

    {:ok, d} =
      Orbital.Estimation.Filter.run(s, @forces, z, [covariance: cov, smoother: true] ++ opts)

    {:ok, c} =
      Orbital.Estimation.Filter.run(
        s,
        @forces,
        z,
        [covariance: cov, smoother: true, relinearize: :every_update] ++ opts
      )

    {:ok, ukf} =
      Orbital.Estimation.Filter.run(
        s,
        @forces,
        z,
        [method: :unscented, covariance: cov, smoother: true] ++ opts
      )

    ukf_error = Orbital.Estimation.FilterReference.max_node_sigma(ukf, c)

    if System.get_env("OD_METRICS"),
      do: IO.inspect(ukf_error, label: "UKF station_fit_test max node sigma")

    assert ukf_error < 0.001

    scaled = fn x, y, p ->
      Enum.zip_with(Matrix.sub(x, y), Matrix.diag(p), fn v, var -> abs(v) / :math.sqrt(var) end)
      |> Enum.max()
    end

    diff =
      Enum.zip_with(d.nodes, c.nodes, fn x, y ->
        scaled.(x.filtered, y.filtered, Orbital.Estimation.Filter.Result.covariance(y))
      end)
      |> Enum.max()

    err =
      scaled.(
        hd(d.nodes).smoothed,
        Problem.state_vector(b.state) ++ [b.parameters.bias],
        b.covariance
      )

    ce =
      Orbital.Estimation.FilterReference.covariance_error(
        Orbital.Estimation.Filter.Result.covariance(hd(d.nodes), :smoothed),
        b.covariance
      )

    if System.get_env("OD_METRICS"),
      do: IO.inspect({diff, err, ce}, label: "GEO policy and batch comparison")

    assert diff < 0.01 and err < 0.05 and ce < 0.01
  end

  test "KVN writer and decoder feed a station-only fit" do
    {s, z, p} = arc(:geo)

    decoded =
      Enum.flat_map(Enum.group_by(z, & &1.site), fn {site, items} ->
        rows =
          Enum.flat_map(items, fn o ->
            t = Orbital.Ccsds.Epoch.format(o.epoch)

            case o.observed do
              [r] ->
                [{"RANGE", t, r}]

              [a, e] ->
                [{"ANGLE_1", t, a * 180 / :math.pi()}, {"ANGLE_2", t, e * 180 / :math.pi()}]
            end
          end)

        seg = %Codec.Segment{
          metadata: %{
            "TIME_SYSTEM" => "UTC",
            "PARTICIPANT_1" => site.id,
            "PARTICIPANT_2" => "SAT",
            "MODE" => "SEQUENTIAL",
            "PATH" => "1,2,1",
            "ANGLE_TYPE" => "AZEL",
            "RANGE_UNITS" => "km"
          },
          observations: rows
        }

        {:ok, example} =
          File.read!("../orbital_ccsds/test/fixtures/tdm/e08.kvn")
          |> Codec.decode()

        {:ok, bytes} = Codec.encode(%{example | segments: [seg]})
        {:ok, %{segments: [decoded]}} = Codec.decode(bytes)

        {:ok, measurements} =
          Tdm.measurements(decoded, %{site.id => site},
            spacecraft: "SAT",
            scaling: :half,
            noise: %{range: 0.005, azel: 1.0e-5 * 180 / :math.pi()}
          )

        measurements
      end)

    fit = estimate(s, decoded, p)

    assert Vector3.norm(Vector3.subtract(fit.state.position_km, s.initial_state.position_km)) <
             1.0e-6
  end
end
