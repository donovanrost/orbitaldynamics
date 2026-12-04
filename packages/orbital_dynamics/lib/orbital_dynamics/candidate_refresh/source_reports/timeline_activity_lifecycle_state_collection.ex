defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityLifecycleStateCollection do
  @moduledoc false

  # timeline_activity_lifecycle_state.v1 states: direct states, result
  # artifacts themselves and their nested states, keyword lists as maps.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @state_keys [
    "source_timeline_activity_lifecycle_state",
    "timeline_activity_lifecycle_state"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@state_keys),
      result_artifact: [:artifact_as_is | @state_keys],
      entries: :maps,
      report?: &lifecycle_state_source?/1
    )
  end

  defp lifecycle_state_source?(%{} = state) do
    schema_contract = Map.get(state, "schema_contract") || Map.get(state, :schema_contract)
    model = Map.get(state, "model") || Map.get(state, :model)

    schema_contract == "timeline_activity_lifecycle_state.v1" or
      model == "artifact_only_timeline_activity_lifecycle_state"
  end

  defp lifecycle_state_source?(_state), do: false
end
