# Run from packages/orbital_dynamics:
#   mix run ../../refactor/scripts/C5d/extract_trace_fixture.exs
# Builds a few real resource_state_trace.v1 artifacts from the producer (study_results holds
# none) so the equivalence corpus has valid base artifacts. Writes the orbital_planning fixture.
summary = fn over ->
  Map.merge(
    %{
      spacecraft_id: "sc_1",
      battery_capacity_wh: 100,
      battery_energy_used_wh: 20,
      storage_capacity_mb: 100,
      storage_used_mb: 10,
      assumptions: %{initial_state: :operator_declared},
      provenance: %{source_quality: :operator_supplied, trust_boundary: :operator_declared}
    },
    over
  )
end

activity = fn id, from, to, effects ->
  {prov, effects} = Keyword.pop(effects, :provenance, %{})
  {ass, effects} = Keyword.pop(effects, :assumptions, %{})

  %{
    id: id,
    type: "observe",
    spacecraft_id: "sc_1",
    starts_at_s: from,
    ends_at_s: to,
    resource_effects: effects |> Map.new() |> Map.put(:assumptions, ass) |> Map.put(:provenance, prov)
  }
end

traces = [
  OrbitalDynamics.resource_state_trace(
    [
      activity.("observe_late", 20, 30, energy_consumed_wh: 15, data_stored_mb: 30, provenance: %{estimate: :payload_profile_a}),
      activity.("downlink_early", 10, 15, energy_generated_wh: 5, data_removed_mb: 5, assumptions: %{link_volume: :declared})
    ],
    summary.(%{}),
    as_of_s: 5,
    source: "selected_timeline_revision:7",
    provenance: %{timeline_revision: 7}
  ),
  OrbitalDynamics.resource_state_trace(
    [activity.("limit_crossing", 10, 20, energy_consumed_wh: 25, data_stored_mb: 30)],
    summary.(%{battery_energy_used_wh: 90, storage_used_mb: 90})
  ),
  OrbitalDynamics.resource_state_trace(
    [activity.("rejected_observation", 10, 20, status: "ignored", ignored_reason: "approval_rejected", energy_consumed_wh: 500, data_stored_mb: 500, provenance: %{approval_revision: "approval:9"})],
    summary.(%{})
  ),
  OrbitalDynamics.resource_state_trace([], summary.(%{})),
  OrbitalDynamics.resource_state_trace(
    [activity.("a", 1, 2, energy_consumed_wh: 1), %{id: "broken"}],
    summary.(%{})
  )
]

out = "../orbital_planning/test/fixtures/study_results/resource_state_traces.json"
File.write!(out, JSON.encode!(traces))
IO.puts("#{length(traces)} traces -> #{out}")
