defmodule Orbital.Evidence.CovarianceOracleTest do
  use ExUnit.Case, async: true
  alias Orbital.Evidence.ExternalTruth.OrekitJ2DragEnvelope, as: Envelope
  alias Orbital.Astro.Environment.ExponentialAtmosphereProvider
  alias Orbital.Astro.ForceModels.AtmosphericDrag
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Astro.StateCovariance
  alias Orbital.Foundation.Matrix

  test "ITRF covariance includes the velocity contribution from Earth rotation" do
    alias Orbital.Astro.EarthOrientation.{Series, Timeline}
    alias Orbital.Foundation.{Epoch, Frame, StateVector}
    root = Path.dirname(Envelope.bundle_path())
    eop = File.read!(Path.join(root, "orekit_13_1_7_itrf_eop_mission_baseline/finals2000A.all"))
    {:ok, series} = Series.parse(eop, column_set: :bulletin_b)
    epoch = Epoch.new!(Date.diff(~D[2024-04-12], ~D[2000-01-01]) * 86400, :utc)
    {:ok, timeline} = Timeline.prepare(series, epoch, Epoch.add(epoch, 7200))
    prior = Matrix.diagonal([0.010, 0.018, 0.007, 0.000012, 0.000009, 0.000006])

    errors =
      for line <- File.stream!(Path.join(root, "orekit_13_1_7_covariance/itrf.csv")) do
        [time | values] = String.split(String.trim(line), ",")
        date = Epoch.add(epoch, String.to_integer(time))
        st = StateVector.new!({7000, 0, 0}, {0, 7.5, 0}, date, Frame.earth_inertial_j2000())
        {:ok, c} = StateCovariance.new(st, {:factor, prior})
        {:ok, fixed} = StateCovariance.change_frame(c, Frame.itrf(), timeline)
        p = StateCovariance.matrix(fixed)
        diag = Matrix.diag(p)
        denom = for i <- 0..5, j <- 0..i, do: :math.sqrt(Enum.at(diag, i) * Enum.at(diag, j))

        Enum.zip([List.flatten(Matrix.pack(p)), values, denom])
        |> Enum.map(fn {v, w, d} -> abs(v - String.to_float(w)) / d end)
        |> Enum.max()
      end

    if System.get_env("COVARIANCE_REPORT"),
      do: IO.inspect(Enum.max(errors), label: "ITRF normalized maximum")

    assert Enum.max(errors) < 5.0e-8
  end

  test "Cartesian, Cd and local covariances agree with the independent Orekit reference" do
    dir = Path.join(Path.dirname(Envelope.bundle_path()), "orekit_13_1_7_covariance")

    refs =
      File.stream!(Path.join(dir, "reference.csv"))
      |> Enum.map(fn line ->
        [id, t | nums] = line |> String.trim() |> String.split(",")
        {id, {String.to_float(t), Enum.map(nums, &String.to_float/1)}}
      end)
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    {:ok, configs} = Envelope.cases()

    errors =
      for config <- configs do
        {s, atm} = Envelope.scenario_and_atmosphere(config)

        forces = [
          {Numerical.Gravity, [degree: 2]},
          {AtmosphericDrag, [atmosphere_provider: {ExponentialAtmosphereProvider, atm}]}
        ]

        int = {Numerical.RK4, [max_step_s: config["integrator_step_s"]]}

        joint =
          Matrix.diagonal([0.010, 0.018, 0.007, 0.000012, 0.000009, 0.000006, 0.08])
          |> List.update_at(1, &List.replace_at(&1, 0, 0.003))
          |> List.update_at(3, &List.replace_at(&1, 1, 0.000004))
          |> List.update_at(6, &List.replace_at(&1, 0, 0.02))

        {:ok, c6} =
          StateCovariance.new(
            s.initial_state,
            {:factor, Enum.take(joint, 6) |> Enum.map(&Enum.take(&1, 6))}
          )

        {:ok, c7} =
          StateCovariance.new(s.initial_state, {:factor, joint}, [{:force, 1, :drag_coefficient}])

        {:ok, r6} = Numerical.propagate_covariance(s, forces, int, c6)
        {:ok, r7} = Numerical.propagate_covariance(s, forces, int, c7)
        rows = refs[config["id"]]
        assert length(rows) == length(r6.covariances)

        for {{t, [ax, ay, az | expected]}, state, a, b} <-
              Enum.zip([rows, r6.trajectory.states, r6.covariances, r7.covariances]) do
          assert Orbital.Foundation.Epoch.to_seconds(state.epoch) == t

          local =
            for {axis, kin} <- [rtn: :rotating, rtn: :inertial, vnc: :rotating, tnw: :rotating] do
              {:ok, c} = StateCovariance.to_local(a, state, axis, kin, {ax, ay, az})
              c
            end

          {errors, []} =
            Enum.map_reduce([a, b | local], expected, fn c, rest ->
              p = StateCovariance.matrix(c)
              n = length(p)
              {truth, tail} = Enum.split(rest, div(n * (n + 1), 2))
              diag = Matrix.diag(p)

              actual =
                for i <- 0..(n - 1), j <- 0..i do
                  {Enum.at(Enum.at(p, i), j), :math.sqrt(Enum.at(diag, i) * Enum.at(diag, j))}
                end

              {Enum.zip_with(actual, truth, fn {v, d}, w -> abs(v - w) / d end) |> Enum.max(),
               tail}
            end)

          errors
        end
      end

    maxima = errors |> Enum.concat() |> Matrix.transpose() |> Enum.map(&Enum.max/1)

    if System.get_env("COVARIANCE_REPORT"),
      do:
        IO.inspect(maxima, label: "normalized maxima (Cartesian, Cd, QSW, frozen QSW, VNC, TNW)")

    assert Enum.max(maxima) <= 1.0e-9, inspect(maxima)
  end
end
