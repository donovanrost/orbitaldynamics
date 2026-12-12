# Run from orbital_evidence with mix run ../orbital_bench/dev/adaptive_orekit_comparison.exs
alias Orbital.Astro.{
  Scenario,
  ForceModels.AtmosphericDrag,
  Environment.ExponentialAtmosphereProvider
}

alias Orbital.Astro.Propagators.Numerical
alias Numerical.{Gravity, DOP853, RK4}
alias Orbital.Evidence.ExternalTruth.{OrekitJ2DragEnvelope, OrekitLeoCase}
alias Orbital.Events.Events.Products
alias Orbital.Events.EventDetectors.Eclipses

alias Orbital.Foundation.{
  CentralBody,
  Ellipsoid,
  StateVector,
  Epoch,
  Frame,
  Spacecraft,
  SurfaceSite,
  Vector3
}

load = fn path -> path |> Path.join("reference-output.json") |> File.read!() |> JSON.decode!() end
state = fn r, v -> StateVector.new!(r, v, Epoch.new!(0.0, :tdb), Frame.earth_inertial_j2000()) end
tight = [abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13, rel: 1.0e-14]

for c <- load.(OrekitJ2DragEnvelope.bundle_path())["cases"] do
  a = c["inputs"]

  body =
    CentralBody.new!(:earth, a["mu_km3_s2"],
      equatorial_radius_km: a["equatorial_radius_km"],
      j2: a["j2"]
    )

  craft =
    Spacecraft.new!(:spacecraft, a["spacecraft_mass_kg"],
      area_m2: a["spacecraft_drag_area_m2"],
      drag_coefficient: a["spacecraft_drag_coefficient"]
    )

  s =
    Scenario.new!(
      :envelope,
      craft,
      state.(List.to_tuple(a["initial_position_km"]), List.to_tuple(a["initial_velocity_km_s"])),
      central_body: body,
      duration_s: a["duration_s"],
      output_step_s: a["output_step_s"]
    )

  atmosphere =
    {ExponentialAtmosphereProvider,
     [
       reference_altitude_km: a["atmosphere_reference_altitude_km"],
       reference_density_kg_m3: a["atmosphere_reference_density_kg_m3"],
       scale_height_km: a["atmosphere_scale_height_km"]
     ]}

  f = [{Gravity, [degree: 2]}, {AtmosphericDrag, [atmosphere_provider: atmosphere]}]
  {:ok, x} = Numerical.propagate(s, f, {DOP853, tight})
  {:ok, y} = Numerical.propagate(s, f, {RK4, [max_step_s: a["integrator_step_s"]]})
  delta = fn u, v -> Vector3.norm(Vector3.subtract(u, v)) end

  for {key, unit, field} <- [
        {:position_km, "m", "position_m"},
        {:velocity_km_s, "m/s", "velocity_m_s"}
      ] do
    pairs =
      for {p, q, ref} <- Enum.zip([x.states, y.states, c["states"]]) do
        adaptive = Vector3.scale(Map.fetch!(p, key), 1000)

        {delta.(adaptive, List.to_tuple(ref[field])),
         delta.(adaptive, Vector3.scale(Map.fetch!(q, key), 1000))}
      end

    IO.inspect(
      {c["id"], unit, Enum.max(Enum.map(pairs, &elem(&1, 0))),
       Enum.max(Enum.map(pairs, &elem(&1, 1)))}
    )
  end
end

body = CentralBody.earth()
body = %{body | reference_ellipsoid: Ellipsoid.sphere(body.equatorial_radius_km)}
craft = Spacecraft.new!(:sat, 120.0, area_m2: 4.0, drag_coefficient: 2.2)

s =
  Scenario.new!(
    :events,
    craft,
    state.({7000.0, 0.0, 0.0}, {0.0, 4.68721425101214, 5.913792592089408}),
    central_body: body,
    duration_s: 21600.0,
    output_step_s: 10.0
  )

forces = [{Gravity, [degree: 2]}, {AtmosphericDrag, []}]
station = SurfaceSite.new!(:station, 0, -60, minimum_elevation_deg: 5)
ref = load.(OrekitLeoCase.bundle_path())["events"]

rows =
  for {name, integrator, dt} <- [
        {:rk4, {RK4, [max_step_s: 10]}, 10},
        {:hermite, {RK4, [max_step_s: 10]}, 10},
        {:default_dense, {DOP853, [retain_steps: 2000]}, 60},
        {:dense, {DOP853, [retain_steps: 2000] ++ tight}, 60}
      ] do
    {:ok, tr} =
      if name in [:rk4, :hermite],
        do: Orbital.Astro.Propagators.J2Drag.propagate(s, max_step_s: 10),
        else: Numerical.propagate(%{s | output_step_s: dt}, forces, integrator)

    for type <- ["access", "eclipse"] do
      opts = [central_body: body, root_tolerance_s: 1.0e-7]

      search = fn ->
        case {type, name} do
          {"access", _} ->
            Products.access(tr, [ground_station: station, earth_orientation: :synthetic] ++ opts)

          {"eclipse", :rk4} ->
            Eclipses.detect_cylindrical(tr,
              central_body: body,
              boundary_refinement: :linear_sample_crossing
            )

          {"eclipse", _} ->
            Products.eclipse(tr, opts)
        end
      end

      {:ok, _} = search.()

      [{_, _}, {us, {:ok, events}}, _] =
        Enum.sort_by(for(_ <- 1..3, do: :timer.tc(search)), &elem(&1, 0))

      epochs =
        Enum.flat_map(events, &[&1.starts_at.seconds_since_j2000, &1.ends_at.seconds_since_j2000])

      # A condition already true at a coverage endpoint produces a clipped window.
      times = Enum.reject(epochs, &(&1 in [0.0, 21600.0]))
      truth = Enum.map(ref[type], & &1["epoch_s"])
      true = length(times) == length(truth)

      IO.inspect(
        {:events, name, type, length(times), us,
         Enum.zip_with(times, truth, &abs(&1 - &2)) |> Enum.max()}
      )

      {{name, type}, times}
    end
  end

rows = rows |> List.flatten() |> Map.new()

for type <- ["access", "eclipse"] do
  delta = Enum.zip_with(rows[{:default_dense, type}], rows[{:dense, type}], &abs(&1 - &2))
  IO.inspect({:dense_self_convergence, type, Enum.max(delta)})
end
