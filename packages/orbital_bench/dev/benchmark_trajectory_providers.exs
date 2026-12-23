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
