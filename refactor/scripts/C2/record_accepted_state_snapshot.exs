# Records the OLD hand-written validators' outcomes for the accepted_planning_state pilot.
#
#   cd packages/orbital_dynamics && mix run ../../refactor/scripts/C2/record_accepted_state_snapshot.exs
#
# The old modules were deleted in C2; this script restores them from git (revision below),
# renames them so they can coexist with the spec modules, builds the mutation corpus from the
# spec, and writes packages/orbital_dynamics/test/fixtures/equivalence/<contract>.json.
# It is kept as the worked example of "record the snapshot, then delete the old code".

alias OrbitalDynamics.Artifact.Spec.Equivalence

rev = "3ea5b2d89"
root = Path.expand("../../..", __DIR__)

for {path, from, to} <- [
      {"packages/orbital_core/lib/orbital_dynamics/orbit_data/accepted_state_contract_checks.ex",
       "OrbitalDynamics.OrbitData.AcceptedStateContractChecks",
       "Legacy.AcceptedStateContractChecks"},
      {"packages/orbital_core/lib/orbital_dynamics/orbit_data/accepted_state_contract.ex",
       "OrbitalDynamics.OrbitData.AcceptedStateContract", "Legacy.AcceptedStateContract"}
    ] do
  {source, 0} = System.cmd("git", ["show", "#{rev}:#{path}"], cd: root)

  source
  |> String.replace(from, to)
  |> String.replace("OrbitalDynamics.OrbitData.Legacy", "Legacy")
  |> Code.compile_string()
end

# Re-point the renamed contract at the renamed checks module.
artifacts =
  Equivalence.find_artifacts(
    "study_results",
    &(Equivalence.matches?(&1, OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec) and
        is_list(&1["spacecraft_states"]))
  )

rows = fn field -> Enum.flat_map(artifacts, &Map.get(&1, field, [])) end

bases = [
  {"accepted_planning_state.v1", OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec, artifacts},
  {"spacecraft_state_estimate.v1", OrbitalDynamics.OrbitData.SpacecraftStateEstimateSpec,
   Enum.map(
     rows.("spacecraft_states"),
     &Map.put(&1, "schema_contract", "spacecraft_state_estimate.v1")
   )},
  {"maneuver_execution_delta.v1", OrbitalDynamics.OrbitData.ManeuverExecutionDeltaSpec,
   Enum.map(
     rows.("maneuver_execution_deltas"),
     &Map.put(&1, "schema_contract", "maneuver_execution_delta.v1")
   )}
]

for {name, spec, base} <- bases do
  corpus = Equivalence.corpus(spec, base)
  path = Path.join(root, "packages/orbital_dynamics/test/fixtures/equivalence/#{name}.json")

  Equivalence.write_snapshot!(
    path,
    corpus,
    Equivalence.contract_issues(Legacy.AcceptedStateContract, name)
  )

  IO.puts("#{name}: #{length(corpus)} corpus entries -> #{path}")
end
