defmodule Orbital.Estimation.FidelityTest do
  use ExUnit.Case, async: true
  alias Orbital.{Estimation, Astro.Scenario}
  alias Orbital.Estimation.GNSS
  alias Orbital.Foundation.Matrix
  alias Orbital.Astro.ForceModels.{AtmosphericDrag, SolarRadiationPressure}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Vector3, Epoch, Frame, StateVector, Spacecraft}

  test "J2 and exponential drag fit noisy fixes from full-force dynamics" do
    :rand.seed(:exsss, {31, 98, 24})
    frame = Frame.earth_inertial_j2000()

    [truth | _] =
      rows =
      File.stream!("test/fixtures/full_force_pv.csv")
      |> Enum.map(fn line ->
        [t, x, y, z, vx, vy, vz] =
          String.split(String.trim(line), ",")
          |> Enum.map(fn v ->
            {n, ""} = Float.parse(v)
            n
          end)

        StateVector.new!({x, y, z}, {vx, vy, vz}, Epoch.new!(t, :utc), frame)
      end)

    fixes =
      for st <- rows do
        o = GNSS.pv(st.epoch, frame, st.position_km, st.velocity_km_s, GNSS.noise(0.003, 1.5e-5))

        %{
          o
          | value:
              Enum.with_index(o.value, fn v, i ->
                v + :rand.normal() * if(i < 3, do: 0.003, else: 1.5e-5)
              end)
        }
      end

    start = %{truth | position_km: Vector3.add(truth.position_km, {1, 0, 0})}

    s =
      Scenario.new!(:leo, Spacecraft.new!(:sat, 250, area_m2: 1, drag_coefficient: 2.2), start,
        duration_s: 3600,
        output_step_s: 60
      )

    {:ok, r} =
      Estimation.estimate(s, [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, []}], fixes,
        editing: false
      )

    filter_cov = GNSS.noise(1.0, 0.001)

    {:ok, filtered} =
      Orbital.Estimation.Filter.run(
        s,
        [{Numerical.Gravity, [degree: 2]}, {AtmosphericDrag, []}],
        fixes,
        covariance: filter_cov,
        editing: false,
        process_noise: {:snc, [frame: :ric, psd: {1.0e-12, 1.0e-11, 1.0e-12}]}
      )

    errors =
      Enum.zip_with(rows, filtered.nodes, fn truth, node ->
        Matrix.sub(Enum.take(node.filtered, 3), Tuple.to_list(truth.position_km))
        |> Enum.zip_with(
          Enum.take(Enum.map(node.covariance_factor, &Matrix.dot(&1, &1)), 3),
          fn d, v ->
            abs(d) / :math.sqrt(v)
          end
        )
      end)
      |> List.flatten()

    if System.get_env("OD_METRICS"),
      do:
        IO.inspect({Enum.count(errors, &(&1 < 3)), length(errors), Enum.max(errors)},
          label: "mismatched filter within 3 sigma"
        )

    assert length(filtered.nodes) == length(rows)
    pos = Vector3.norm(Vector3.subtract(r.state.position_km, truth.position_km))
    vel = Vector3.norm(Vector3.subtract(r.state.velocity_km_s, truth.velocity_km_s))

    if System.get_env("OD_METRICS"),
      do: IO.inspect({pos, vel}, label: "mismatched epoch km and km/s")

    assert r.termination == :converged and pos < 0.01 and vel < 2.0e-5
  end

  test "reflectivity estimated through the SRP parameter sensitivity shrinks its prior" do
    st =
      StateVector.new!(
        {6800, 0, 0},
        {0, 7.65, 0.5},
        Epoch.new!(0, :tdb),
        Frame.earth_inertial_j2000()
      )

    craft =
      Spacecraft.new!(:sail, 100,
        solar_radiation_pressure_area_m2: 40,
        solar_radiation_pressure_coefficient: 1.6
      )

    s = Scenario.new!(:arc, craft, st, duration_s: 7200, output_step_s: 180)
    f = [{Numerical.Gravity, []}, {SolarRadiationPressure, []}]
    {:ok, t} = Numerical.propagate(s, f, {Numerical.DOP853, []})

    fixes =
      Enum.map(t.states, fn st ->
        GNSS.pv(st.epoch, st.frame, st.position_km, st.velocity_km_s, GNSS.noise(0.001, 1.0e-6))
      end)

    trial = %{s | spacecraft: %{craft | solar_radiation_pressure_coefficient: 1.3}}

    prior = %{
      mean: Orbital.Estimation.Problem.state_vector(st) ++ [1.3],
      covariance: Orbital.Foundation.Matrix.identity(7)
    }

    id = {:force, 1, :solar_radiation_pressure_coefficient}

    {:ok, r} =
      Estimation.estimate(trial, f, fixes,
        force_parameters: [id],
        editing: false,
        prior: prior,
        output_epochs: [List.last(t.states).epoch]
      )

    sigma = :math.sqrt(List.last(List.last(r.covariance)))
    assert sigma < 0.1
    assert abs(r.parameters[id] - 1.6) < 3 * sigma
    assert r.termination == :converged
    mapped = r.mapped_covariances[List.last(t.states).epoch]
    assert List.last(List.last(mapped)) == List.last(List.last(r.covariance))
    refute hd(mapped) == hd(r.covariance)
  end
end
