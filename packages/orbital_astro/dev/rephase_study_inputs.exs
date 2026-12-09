# Run from orbital_astro with mix run SCRIPT -- ORIGINAL_STUDIES OUTPUT_STUDIES.
# Input must be the original synthetic J2000 fixtures with zero Earth phase.
alias Orbital.Foundation.Epoch
alias Orbital.Astro.EarthOrientation.Model
[original, out] = Enum.reject(System.argv(), &(&1 == "--"))
epoch = Epoch.new!(0, :tdb)
utc = Epoch.convert!(epoch, :utc)
angle = Model.era(utc.seconds_since_j2000) - 2 * :math.pi()
c = :math.cos(angle)
s = :math.sin(angle)
files = ~w(accepted_planning_state_simple candidate_refresh_orbit_data_v1 candidate_refresh_v1
  leo_constellation_campaign leo_constellation_campaign_repair_v2 leo_constellation_campaign_strategy_v3
  leo_constellation_campaign_strategy_v3_mid leo_constellation_campaign_strategy_v3_small)

for name <- files do
  input = File.read!(Path.join(original, name <> ".json"))
  # Retain published formatting and provenance. Only Cartesian state arrays change.
  data =
    Regex.replace(~r/("(?:position_km|velocity_km_s)"\s*:\s*)(\[[^\]]+\])/, input, fn _,
                                                                                      prefix,
                                                                                      vector ->
      [x, y, z] = :json.decode(vector)
      prefix <> IO.iodata_to_binary(:json.encode([c * x - s * y, s * x + c * y, z]))
    end)

  File.write!(Path.join(out, name <> ".json"), data)
  IO.puts("#{name}  TDB 0 s  delta #{angle} rad")
end

input = File.read!(Path.join(original, "leo_access_demo.json"))

File.write!(
  Path.join(out, "leo_access_demo.json"),
  String.replace(input, ~s("count": 2,), ~s("count": 2,\n      "initial_phase_rad": #{angle},))
)
