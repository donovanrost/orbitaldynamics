defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityStateCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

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

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@state_keys, &entries/2)
    |> Kernel.++(
      result_artifact_states(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      )
    )
    |> TimelineCollection.accepted_reports(
      &activity_state_source?/1,
      &TimelineCollection.stringify_keys/1
    )
  end

  defp result_artifact_states(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      EntryFallbacks.map_entry(path, artifact, fn entry_path, entry_artifact ->
        TimelineCollection.nested_entries(
          entry_path,
          TimelineCollection.stringify_keys(entry_artifact),
          @state_keys,
          &entries/2,
          inherit_fun
        )
      end)
    end)
  end

  defp entries(path, state) do
    TimelineCollection.entries(
      path,
      state,
      &TimelineCollection.stringify_keys/1,
      &activity_state_source?/1
    )
  end

  defp activity_state_source?(%{} = state) do
    schema_contract = Map.get(state, "schema_contract") || Map.get(state, :schema_contract)
    model = Map.get(state, "model") || Map.get(state, :model)

    schema_contract in @schema_contracts or model in @models
  end

  defp activity_state_source?(_state), do: false
end
