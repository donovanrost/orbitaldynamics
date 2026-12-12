defmodule Orbital.Evidence.SolarRadiationPressureTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Environment.Ephemeris, Scenario}
  alias Orbital.Astro.ForceModels.SolarRadiationPressure, as: SRP
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Events.EventDetectors.Eclipses
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector, Vector3}
  @dir Path.expand("../../priv/validation/external_truth/orekit_13_1_7_srp", __DIR__)
  setup_all do
    {:ok, k} =
      Ephemeris.load(
        Path.expand("../../../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)
      )

    handles =
      for body <- [:sun, :moon] do
        {:ok, h} =
          Ephemeris.prepare(
            k,
            body,
            :earth,
            {Epoch.new!(827_279_000, :tai), Epoch.new!(839_840_000, :tai)},
            axes: :eci_j2000,
            outputs: :position
          )

        {body, h}
      end

    {:ok, handles: handles}
  end

  defp rows(file),
    do:
      File.read!(Path.join(@dir, file))
      |> String.split("\n", trim: true)
      |> Enum.map(&String.split(&1, ","))

  defp n(s), do: elem(Float.parse(s), 0)
  defp vec(s), do: Enum.map(s, &n/1) |> List.to_tuple()

  defp scenario(t, r, v, dt, step) do
    sc =
      Spacecraft.new!(:sat, 100,
        solar_radiation_pressure_area_m2: 10,
        solar_radiation_pressure_coefficient: 1.3
      )

    state = StateVector.new!(r, v, Epoch.new!(t, :tai), Frame.earth_inertial_j2000())
    Scenario.new!(:check, sc, state, duration_s: dt, output_step_s: step)
  end

  defp distance(a, b), do: Vector3.subtract(a, b) |> Vector3.norm()

  defp solver(cap),
    do:
      {Numerical.DOP853,
       [max_step_s: cap, abs_position_km: 1.0e-9, abs_velocity_km_s: 1.0e-12, rel: 1.0e-14]}

  defp metric(x), do: if(System.get_env("SRP_METRICS"), do: IO.inspect(x))

  test "Orekit accelerations in sunlight, penumbra and umbra", %{handles: h} do
    for [id, t | fields] <- rows("spots.csv") do
      [r, a, sun, moon] = Enum.chunk_every(fields, 3)
      s = scenario(n(t), vec(r), {0, 7, 0}, 1, 1)
      {:ok, p} = SRP.prepare(h, s)
      actual = SRP.acceleration(p, n(t), vec(r), nil, nil)
      ray = Vector3.subtract(vec(r), vec(sun))
      full = p.factor * p.cr / Vector3.dot(ray, ray)

      {nu, _} =
        Orbital.Astro.Environment.Shadow.lighting(vec(r), vec(sun), [
          {{0, 0, 0}, p.earth_radius_km},
          {vec(moon), 1737.4}
        ])

      same = Vector3.scale(ray, full * nu / Vector3.norm(ray))
      matched = distance(same, vec(a)) / full
      metric({:matched_spot, id, matched})
      assert matched <= Enum.at([5.0e-15, 0, 4.0e-11, 1.0e-13, 0, 1.0e-9], String.to_integer(id))
      relative = distance(actual, vec(a)) / full
      metric({:spot, id, relative})
      assert relative <= Enum.at([5.0e-12, 0, 4.0e-10, 4.0e-9, 0, 1.0e-9], String.to_integer(id))
    end
  end

  test "solar pressure differential displacements on LEO, GEO and Molniya arcs", %{handles: h} do
    assert length(rows("arcs.csv")) == 18

    for {[id, cap], pair} <- Enum.group_by(rows("arcs.csv"), fn [i, _, c | _] -> [i, c] end) do
      [off, on] =
        Enum.map(pair, fn [_, flag, _, t, dt | fields] ->
          [r, v, final, _] = Enum.chunk_every(fields, 3)
          s = scenario(n(t), vec(r), vec(v), n(dt), n(dt))
          forces = [{Numerical.Gravity, []}] ++ if(flag == "true", do: [{SRP, h}], else: [])
          {:ok, tr} = Numerical.propagate(s, forces, solver(n(cap)))
          stats = tr.assumptions.controller.stats
          metric({:arc_rhs, id, cap, flag, stats.stage_rhs + stats.dense_rhs + stats.initial_rhs})
          Vector3.subtract(List.last(tr.states).position_km, vec(final))
        end)

      residual_mm = distance(off, on) * 1.0e6
      metric({:differential_mm, id, cap, residual_mm})

      budget_mm = %{
        "0" => %{"30" => 65, "15" => 15, "2" => 0.04},
        "1" => %{"120" => 10, "60" => 2.0, "8" => 0.09},
        "2" => %{"120" => 50, "60" => 2.5, "8" => 0.45}
      }

      assert residual_mm < budget_mm[id][cap]
    end
  end

  test "root-solved Earth and lunar contacts on the August solar eclipse", %{handles: h} do
    rows = rows("contacts.csv")
    [_, _, _, t, _, x, y, z, vx, vy, vz] = hd(rows)
    s = scenario(n(t), vec([x, y, z]), vec([vx, vy, vz]), 6000, 5)
    {:ok, tr} = Numerical.propagate(s, [{Numerical.Gravity, []}], solver(5))
    {:ok, events} = Eclipses.detect(tr, h)
    windows = Enum.flat_map(events, & &1.metadata.contacts)

    forces = [{Numerical.Gravity, []}, {SRP, h}]
    {:ok, automatic} = Numerical.propagate(s, forces, {Numerical.DOP853, [retain_steps: 500]})

    {:ok, capped} =
      Numerical.propagate(s, forces, {Numerical.DOP853, [max_step_s: 1, locate_contacts: false]})

    endpoint_error_m =
      distance(List.last(automatic.states).position_km, List.last(capped.states).position_km) *
        1000

    metric({:august_endpoint_m, endpoint_error_m})
    assert endpoint_error_m < 0.1
    {:ok, reference_events} = Eclipses.detect(capped, h)

    [inner] =
      for e <- reference_events,
          w <- e.metadata.contacts,
          w.occulter == :moon and w.regime == :umbra,
          do: w

    dense = automatic.assumptions.dense_ephemeris
    ends = for {_, stop, _} <- Tuple.to_list(dense.segments), do: stop + dense.origin

    for contact <- [inner.starts_at_s, inner.ends_at_s] do
      delta = Enum.min_by(ends, &abs(&1 - contact)) - contact
      metric({:august_automatic_boundary_error_s, delta})
      assert abs(delta) < 0.001
    end

    {:ok, coarse} =
      Numerical.propagate(%{s | output_step_s: 60}, [{Numerical.Gravity, []}], solver(5))

    {:ok, coarse_events} = Eclipses.detect(coarse, h)

    [totality] =
      for e <- coarse_events,
          w <- e.metadata.contacts,
          w.occulter == :moon and w.regime == :umbra,
          do: w

    metric({:coarse_totality_s, totality.starts_at_s - n(t), totality.ends_at_s - n(t)})
    assert_in_delta totality.starts_at_s - n(t), 1789.0916806038097, 0.00005
    assert_in_delta totality.ends_at_s - n(t), 1810.9193237328286, 0.00005

    for [moon, inner, exit, t, dt | _] <- rows do
      body = if moon == "true", do: :moon, else: :earth
      kind = if inner == "true", do: :umbra, else: :any_obscuration
      key = if exit == "true", do: :ends_at_s, else: :starts_at_s

      err =
        for(w <- windows, w.occulter == body and w.regime == kind, do: abs(w[key] - n(t) - n(dt)))
        |> Enum.min()

      metric({:contact_us, body, kind, err * 1.0e6})
      assert err < 1.0e-5
    end
  end
end
