# Export physical inputs only; no Elixir-computed states or geometry are sent to Orekit.
alias Orbital.MissionReference.ReferenceMission
[directory] = System.argv()
config = ReferenceMission.load!("priv/studies/reference_illumination.json")
p = ReferenceMission.prepare!(config)
[request] = p.requests
[design] = p.metadata["orbit_estimates"]
[spec] = config["assets"]
body = p.context.body

properties = %{
  "semi_major_axis_m" => (body.equatorial_radius_km + spec["altitude_km"]) * 1000,
  "inclination_deg" => design["inclination_deg"],
  "raan_deg" => design["raan_deg"],
  "argument_of_latitude_deg" => spec["initial_argument_of_latitude_deg"],
  "mu_m3_s2" => body.mu_km3_s2 * 1.0e9,
  "radius_m" => body.equatorial_radius_km * 1000,
  "j2" => body.j2,
  "target_latitude_deg" => request.subject.latitude_deg,
  "target_longitude_deg" => request.subject.longitude_deg,
  "target_altitude_m" => request.subject.altitude_km * 1000
}

File.mkdir_p!(directory)

File.write!(
  Path.join(directory, "case.properties"),
  Enum.map_join(Enum.sort(properties), "\n", fn {k, v} -> "#{k}=#{v}" end) <> "\n"
)

File.write!(Path.join(directory, "case.properties"), """
epoch_utc=2024-04-12T12:00:00
tai_minus_utc_s=37
duration_s=7200
sample_step_s=300
integrator_step_s=10
""", [:append])
