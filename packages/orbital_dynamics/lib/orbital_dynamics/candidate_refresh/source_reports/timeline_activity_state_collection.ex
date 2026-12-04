defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityStateCollection do
  @moduledoc false

  # Timeline activity, activity status and activity approval states: direct
  # states, result artifacts themselves and their nested states, keyword lists
  # as maps.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @state_keys [
    "source_timeline_activity_state",
    "timeline_activity_state",
    "source_timeline_activity_status_state",
    "timeline_activity_status_state",
    "source_timeline_activity_approval_state",
    "timeline_activity_approval_state"
  ]

  @schema_contracts [
    "timeline_activity_state.v1",
    "timeline_activity_status_state.v1",
    "timeline_activity_approval_state.v1"
  ]

  @models [
    "artifact_only_timeline_activity_state",
    "artifact_only_timeline_activity_status_state",
    "artifact_only_timeline_activity_approval_state"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@state_keys),
      result_artifact: [:artifact_as_is | @state_keys],
      entries: :maps,
      report?: &activity_state_source?/1
    )
  end

  defp activity_state_source?(%{} = state) do
    schema_contract = Map.get(state, "schema_contract") || Map.get(state, :schema_contract)
    model = Map.get(state, "model") || Map.get(state, :model)

    schema_contract in @schema_contracts or model in @models
  end

  defp activity_state_source?(_state), do: false
end
