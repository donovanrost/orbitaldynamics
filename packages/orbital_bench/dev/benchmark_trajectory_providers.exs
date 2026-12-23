# Run from packages/orbital_dynamics so all registered trajectory sources are loaded.
alias Orbital.Astro.{AccessGeometry, Scenario, SphericalScene}
alias Orbital.Astro.Trajectory.Provider
alias Orbital.Foundation.{CentralBody, Ellipsoid, Spacecraft, SurfaceSite, Vector3}
alias Orbital.MissionReference.ReferenceMission

mission =
  ReferenceMission.load!(
    Application.app_dir(:orbital_mission_reference, "priv/studies/reference_horizon.json")
  )

[asset] = mission["assets"]
angle = 21 * :math.pi() / 180
r = 42164
v = :math.sqrt(398_600.4418 / r)

cart = %{
  "position_km" => [r * :math.cos(angle), r * :math.sin(angle), 0],
  "velocity_km_s" => [-v * :math.sin(angle), v * :math.cos(angle), 0]
}

geo =
  asset
  |> Map.drop(~w(altitude_km initial_argument_of_latitude_deg local_time_ascending_node_h))
  |> Map.put("initial_state", cart)

spk = File.read!("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")

cases = [
  {"VLEO", Map.put(asset, "altitude_km", 250),
   %{"kind" => "numerical", "gravity" => "j2", "drag" => %{"area_m2" => 2, "coefficient" => 2.2}},
   86400},
  {"GEO", geo,
   %{
     "kind" => "numerical",
     "gravity" => "j2",
     "third_body" => %{"spk_base64" => Base.encode64(spk)}
   }, 86400},
  {"SGP4", asset,
   %{
     "kind" => "sgp4",
     "format" => "tle",
     "source" => File.read!("test/fixtures/trajectory/synthetic.tle")
   }, 86400},
  {"OEM", asset,
   %{"kind" => "ephemeris", "source" => File.read!("test/fixtures/trajectory/synthetic.oem")},
   300}
]

for {label, seed, spec, duration} <- cases do
  p =
    ReferenceMission.prepare!(%{
      mission
      | "assets" => [seed],
        "duration_s" => duration,
        "sample_step_s" => 30,
        "max_step_s" => 5
    })

  [a] = p.assets
  initial = hd(a.trajectory.states)

  scenario =
    Scenario.new!(a.id, Spacecraft.new!(a.id, seed["dry_mass_kg"]), initial,
      duration_s: duration,
      output_step_s: 30
    )

  ctx = %{
    scenario: scenario,
    epoch: initial.epoch,
    duration: duration,
    step: 30,
    environment: p.context.environment_config
  }

  run = fn -> Provider.prepare!(spec, ctx) end
  source = run.()
  states = Provider.states(source)
  e = source.assumptions["trajectory_provider"]

  samples =
    for _ <- 1..5 do
      {us, _} = :timer.tc(run)
      us / 1000
    end

  IO.inspect(
    {label, duration, Enum.at(Enum.sort(samples), 2),
     Map.take(e, ~w(max_position_residual_m max_velocity_residual_m_s))}
  )

  if spec["kind"] == "numerical" do
    alias Orbital.Astro.Environment.Ephemeris
    alias Orbital.Astro.ForceModels.{AtmosphericDrag, ThirdBody}
    alias Orbital.Astro.Propagators.Numerical
    alias Orbital.Astro.Trajectory.Hermite
    alias Orbital.Foundation.Epoch

    # Integrate separately at tighter tolerances. Check 11 s after each knot,
    # away from both knots and the three certificate samples.
    {direct, extra} =
      if label == "VLEO" do
        craft = %{scenario.spacecraft | area_m2: 2.0, drag_coefficient: 2.2}
        {%{scenario | spacecraft: craft}, {AtmosphericDrag, []}}
      else
        {:ok, kernel} = Ephemeris.load({:binary, spk})
        span = {initial.epoch, Epoch.add(initial.epoch, duration)}

        bodies =
          for {target, gm} <- Orbital.Astro.Trajectory.Numerical.third_body_gm() do
            {:ok, pos} =
              Ephemeris.prepare(kernel, target, :earth, span,
                axes: :eci_j2000,
                outputs: :position
              )

            {pos, gm, kernel.sha256}
          end

        {scenario, {ThirdBody, bodies}}
      end

    times = Enum.to_list(11..(duration - 1)//30)
    forces = [{Numerical.Gravity, [degree: 2]}, extra]

    solver =
      {Numerical.DOP853,
       [abs_position_km: 1.0e-10, abs_velocity_km_s: 1.0e-13, rel: 1.0e-14, max_step_s: 5.0]}

    {:ok, truth} = Numerical.propagate_at(direct, forces, solver, times)

    {pmax, vmax} =
      Enum.zip_reduce([states, tl(states), truth.states], {0.0, 0.0}, fn [a, b, t], {p, v} ->
        sample = Hermite.sample(a, b, 11.0, 30.0, t.epoch)

        {max(p, 1000 * Vector3.norm(Vector3.subtract(sample.position_km, t.position_km))),
         max(v, 1000 * Vector3.norm(Vector3.subtract(sample.velocity_km_s, t.velocity_km_s)))}
      end)

    IO.inspect(%{
      independent_position_m: pmax,
      independent_velocity_m_s: vmax,
      checks: length(times)
    })

    base = List.last(a.trajectory.states)
    target = List.last(states)
    {:ok, env} = SphericalScene.environment_at(p.context, target)

    {lat, lon, _} =
      Ellipsoid.from_cartesian(
        CentralBody.surface(p.context.body),
        SphericalScene.fixed(env, base.position_km)
      )

    {up, origin} = AccessGeometry.site(SurfaceSite.new!("site", lat, lon), p.context.body)
    direction = fn s -> Vector3.subtract(SphericalScene.fixed(env, s.position_km), origin) end
    x = direction.(base)
    y = direction.(target)
    true = Vector3.dot(up, x) > 0 and Vector3.dot(up, y) > 0
    delta = Vector3.norm(Vector3.subtract(base.position_km, target.position_km))

    separation =
      :math.atan2(Vector3.norm(Vector3.cross(x, y)), Vector3.dot(x, y)) * 180 / :math.pi()

    IO.inspect(%{separation_km: delta, site_pointing_difference_deg: separation})
  end
end
