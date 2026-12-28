# Run from orbital_estimation with mix run ../orbital_bench/dev/estimation.exs [grid|fleet|fixture].
# The full-force grid and fixture use the optional gravity and MSIS native builds.
alias Orbital.Astro.{
  Environment.Ephemeris,
  Environment.NRLMSISE00,
  EarthOrientation.Timeline,
  ForceModels.AtmosphericDrag,
  ForceModels.GravityField,
  ForceModels.SolarRadiationPressure,
  ForceModels.ThirdBody,
  Propagators.Numerical,
  ReferenceData,
  ReferenceData.MsisWeather,
  Scenario
}

alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
alias Orbital.Estimation
alias Orbital.Estimation.{GNSS, Problem}

Code.require_file(
  "../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_gravity_field/synthetic.exs",
  __DIR__
)

defmodule EstimationBench do
  def scenario(duration, cadence) do
    t = Date.diff(~D[2026-01-06], ~D[2000-01-01]) * 86400 - 43200
    epoch = Epoch.new!(t, :utc)
    speed = :math.sqrt(398_600.4418 / 6778.1363)

    st =
      StateVector.new!(
        {6778.1363, 0, 0},
        {0, speed * 0.6, speed * 0.8},
        epoch,
        Frame.earth_inertial_j2000()
      )

    craft =
      Spacecraft.new!(:sat, 250,
        area_m2: 1,
        drag_coefficient: 2.2,
        solar_radiation_pressure_area_m2: 4,
        solar_radiation_pressure_coefficient: 1.2
      )

    Scenario.new!(:leo, craft, st, duration_s: duration, output_step_s: cadence)
  end

  def full(s, field \\ :synthetic) do
    epoch = s.initial_state.epoch
    {:ok, timeline} = Timeline.prepare(:nominal, epoch, Epoch.add(epoch, 86400))
    frame = {:iers, timeline}

    library = fn name ->
      dir = System.get_env("FORCE_LIBS", "../orbital_astro/native/#{name}/target/release")
      Path.join(dir, "liborbital_#{name}")
    end

    :ok = GravityField.Native.load(library.("gravity_field"))

    :ok = NRLMSISE00.Native.load(library.("msis"))

    {:ok, c} =
      case field do
        :synthetic -> GravityField.Coefficients.parse(SyntheticGravity.gfc(70), degree: 70)
        path -> GravityField.Coefficients.load(path, degree: 20)
      end

    {:ok, g} = GravityField.prepare_field(c, backend: :native, outputs: :both)

    [header, row | _] =
      File.read!("../orbital_astro/test/fixtures/reference_data/synthetic_sw.csv")
      |> String.split("\n")

    [_, values] = String.split(row, ",", parts: 2)
    weather = Enum.map_join(-10..2, "\n", fn i -> "#{Date.add(~D[2026-01-06], i)},#{values}" end)

    {:ok, input} =
      ReferenceData.ingest(:celestrak_sw_csv, header <> "\n" <> weather <> "\n",
        source: "synthetic"
      )

    {:ok, w} = MsisWeather.prepare(input)
    {:ok, k} = Ephemeris.load("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")
    et = Epoch.convert!(epoch, :tdb)

    bodies =
      for {body, gm} <- [{:sun, 132_712_440_041.27942}, {:moon, 4902.8001184575496}] do
        {:ok, h} =
          Ephemeris.prepare(k, body, :earth, {Epoch.add(et, -1), Epoch.add(et, 86401)},
            axes: :eci_j2000,
            outputs: :position
          )

        {h, gm, "DE440"}
      end

    [
      {GravityField, [field: g, body_frame: frame]},
      {AtmosphericDrag,
       [atmosphere_provider: {NRLMSISE00, [weather: w, body_frame: frame, backend: :native]}]},
      {ThirdBody, bodies},
      {SolarRadiationPressure, [sun: elem(hd(bodies), 0)]}
    ]
  end

  def observations(s, f) do
    {:ok, t} = Numerical.propagate(s, f, {Numerical.DOP853, []})
    cov = GNSS.noise(0.003, 1.5e-5)

    Enum.map(t.states, fn st ->
      GNSS.pv(st.epoch, st.frame, st.position_km, st.velocity_km_s, cov)
    end)
  end

  def trial(s, offset),
    do: %{
      s
      | initial_state: %{
          s.initial_state
          | position_km:
              Vector3.add(s.initial_state.position_km, {0, -0.8 * offset, 0.6 * offset}),
            velocity_km_s: Vector3.add(s.initial_state.velocity_km_s, {0, -0.0008, 0.0006})
        }
    }

  def fit(s, f, z, params, offset) do
    s = trial(s, offset)

    prior =
      if params != [] do
        sigmas = [10, 10, 10, 0.01, 0.01, 0.01, 0.2, 0.3]

        %{
          mean: Problem.state_vector(s.initial_state) ++ [2.2, 1.2],
          covariance:
            Enum.with_index(sigmas, fn sigma, i ->
              List.replace_at(List.duplicate(0, 8), i, sigma * sigma)
            end)
        }
      end

    {:ok, r} =
      Estimation.estimate(s, f, z,
        force_parameters: params,
        prior: prior,
        editing: false,
        tolerance: if(params == [], do: 1.0e-3, else: 0.1),
        profile: true
      )

    :converged = r.termination
    r
  end

  def median(values), do: Enum.at(Enum.sort(values), div(length(values), 2))

  def shift_validation do
    alias Orbital.Estimation.Station.Geometry
    alias Orbital.Foundation.{Epoch, Frame, Vector3}
    alias Orbital.Astro.{FrameTransform, Propagators.Numerical}
    s = EstimationBench.scenario(3600, 60)
    f = EstimationBench.full(s)

    for {reg, r, dt} <- [{:leo, 6778.1363, 0.012}, {:geo, 42164, 0.15}] do
      v = :math.sqrt(s.central_body.mu_km3_s2 / r)

      s = %{
        s
        | initial_state: %{
            s.initial_state
            | position_km: {r, 0, 0},
              velocity_km_s: {0, v * 0.6, v * 0.8}
          }
      }

      ts = for t <- 60..3600//60, offset <- [-dt, 0], do: t + offset
      {:ok, res} = Numerical.propagate_variational_at(s, f, {Numerical.DOP853, []}, ts)

      errs =
        for [b, e] <- Enum.chunk_every(res.trajectory.states, 2) do
          {p, v} =
            Geometry.shift(Geometry.motion(e.position_km, e.velocity_km_s, s.central_body), -dt)

          td = Epoch.add(e.epoch, -2 * dt)

          {:ok, tr} =
            FrameTransform.prepare(
              Frame.itrf(),
              Frame.earth_inertial_j2000(),
              e.epoch,
              Orbital.Astro.EarthOrientation.Timeline.nominal()
            )

          {:ok, at} =
            FrameTransform.prepare(
              Frame.itrf(),
              Frame.earth_inertial_j2000(),
              td,
              Orbital.Astro.EarthOrientation.Timeline.nominal()
            )

          fixed = {4000.0, 3000.0, 3900.0}
          w = Vector3.scale(tr.omega, -1)
          spin = Vector3.norm(w)
          site = %{axis: Vector3.scale(w, 1 / spin), spin: spin}

          predicted =
            Geometry.rotate(
              FrameTransform.position(tr, fixed),
              site,
              Epoch.to_seconds(td) - Epoch.to_seconds(e.epoch)
            )

          expected = FrameTransform.position(at, fixed)

          {Vector3.norm(Vector3.subtract(p, b.position_km)) * 1.0e6,
           Vector3.norm(Vector3.subtract(v, b.velocity_km_s)) * 1.0e6,
           Vector3.norm(Vector3.subtract(predicted, expected)) * 1.0e6}
        end

      IO.inspect({reg, Enum.map(0..2, fn i -> errs |> Enum.map(&elem(&1, i)) |> Enum.max() end)},
        label: "max mm, mm/s, station mm"
      )
    end
  end

  def grid do
    full = full(scenario(86400, 60))

    for duration <- [3600, 86400], cadence <- [60, 10], mode <- [:j2, :full] do
      s = scenario(duration, cadence)

      {f, params} =
        if mode == :j2,
          do: {[{Numerical.Gravity, [degree: 2]}], []},
          else:
            {full,
             [{:force, 1, :drag_coefficient}, {:force, 3, :solar_radiation_pressure_coefficient}]}

      z = observations(s, f)

      for off <- [1, 5] do
        _ = fit(s, f, z, params, off)
        runs = for _ <- 1..3, do: :timer.tc(fn -> fit(s, f, z, params, off) end)
        {wall, results} = Enum.unzip(runs)
        rows = Enum.flat_map(results, & &1.history)

        stages =
          for key <- [:propagation_us, :evaluation_us, :qr_us, :solution_us],
              do: round(Enum.sum(Enum.map(rows, & &1[key])) / length(rows))

        IO.inspect({mode, duration, cadence, off, hd(results).updates, median(wall), stages},
          label: "fit / stage us",
          charlists: :as_lists
        )
      end
    end
  end

  defp sample_memory(peak) do
    receive do
      :stop -> peak
    after
      20 -> sample_memory(max(peak, :erlang.memory(:total)))
    end
  end

  def fleet do
    s = scenario(600, 60)
    f = full(s)
    z = observations(s, f)
    params = [{:force, 1, :drag_coefficient}, {:force, 3, :solar_radiation_pressure_coefficient}]

    for k <- [1, 4, 8] do
      :erlang.system_flag(:schedulers_online, k)

      run = fn ->
        results =
          Task.async_stream(1..64, fn i -> fit(s, f, z, params, 1 + i / 1000).updates end,
            max_concurrency: k,
            ordered: true,
            timeout: :infinity
          )
          |> Enum.to_list()

        true = Enum.all?(results, &match?({:ok, _}, &1))
      end

      run.()

      trials =
        for _ <- 1..3 do
          monitor = Task.async(fn -> sample_memory(:erlang.memory(:total)) end)
          {us, _} = :timer.tc(run)
          send(monitor.pid, :stop)
          {us, Task.await(monitor)}
        end

      {times, peaks} = Enum.unzip(trials)

      IO.inspect({k, median(times), median(peaks)},
        label: "fleet schedulers / us / peak sampled BEAM bytes"
      )
    end
  end
end

case System.argv() do
  ["filter", mode] ->
    Code.require_file("sequential_estimation.exs", __DIR__)
    apply(SequentialEstimationBench, :run, [mode])

  ["shift"] ->
    EstimationBench.shift_validation()

  ["fleet"] ->
    EstimationBench.fleet()

  ["terms", dir] ->
    Code.require_file("receiver_truth.exs", __DIR__)
    apply(ReceiverTruth, :terms, [dir])

  ["receiver", dir] ->
    Code.require_file("receiver_truth.exs", __DIR__)
    apply(ReceiverTruth, :generate, [dir])

  ["fixture"] ->
    s = EstimationBench.scenario(3600, 60)
    z = EstimationBench.observations(s, EstimationBench.full(s))
    path = "test/fixtures/full_force_pv.csv"
    File.mkdir_p!(Path.dirname(path))

    File.write!(
      path,
      Enum.map_join(z, "\n", fn fix ->
        Enum.join([Epoch.to_seconds(fix.epoch) | fix.value], ",")
      end) <> "\n"
    )

  _ ->
    EstimationBench.grid()
end
