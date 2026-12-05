# Run from packages/orbital_dynamics: mix run ../../refactor/scripts/C3/extract_accepted_state_fixture.exs
# Writes every accepted_planning_state artifact found in study_results (same order the C2
# equivalence harness saw) to the orbit_data fixture used by its contract test.
alias OrbitalDynamics.Artifact.Spec.Equivalence
spec = OrbitalDynamics.OrbitData.AcceptedPlanningStateSpec
found = Equivalence.find_artifacts("study_results", &Equivalence.matches?(&1, spec))
out = "../orbital_orbit_data/test/fixtures/study_results/accepted_planning_states.json"
File.write!(out, JSON.encode!(found))
IO.puts("#{length(found)} artifacts -> #{out}")
