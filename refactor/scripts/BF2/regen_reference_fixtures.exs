# Regenerates study_results/validation_reference_fixtures.json exactly as
# test/orbital_dynamics/validation_test.exs "builds deterministic reference fixture reports"
# compares it (run from packages/orbital_dynamics; MIX_ENV=test compiles test/support:
#   MIX_ENV=test mix run ../../refactor/scripts/BF2/regen_reference_fixtures.exs).
report = OrbitalDynamics.Validation.DeterministicReferenceFixtureReport.build()
File.write!("study_results/validation_reference_fixtures.json", (report |> :json.encode() |> IO.iodata_to_binary()) <> "\n")
IO.puts("fixtures: #{report["fixture_count"]}")
