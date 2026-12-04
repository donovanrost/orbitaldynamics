defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineLifecycleStateCollection do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.EntryFallbacks
  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineCollection

  @summary_keys [
    "source_timeline_lifecycle_state_summary",
    "timeline_lifecycle_state_summary"
  ]

  def reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    refresh
    |> TimelineCollection.direct_entries(@summary_keys, &entries/2)
    |> Kernel.++(
      result_artifact_summaries(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      )
    )
    |> TimelineCollection.accepted_reports(&summary?/1, &TimelineCollection.stringify_keys/1)
  end

  defp result_artifact_summaries(refresh, source_result_artifacts_fun, inherit_fun) do
    refresh
    |> source_result_artifacts_fun.()
    |> Enum.flat_map(fn {path, artifact} ->
      EntryFallbacks.map_entry(path, artifact, fn entry_path, entry_artifact ->
        TimelineCollection.nested_entries(
          entry_path,
          TimelineCollection.stringify_keys(entry_artifact),
          @summary_keys,
          &entries/2,
          inherit_fun
        )
      end)
    end)
  end

  defp entries(path, value) do
    TimelineCollection.entries(
      path,
      value,
      &TimelineCollection.stringify_keys_preserving_lists/1,
      &summary?/1
    )
  end

  defp summary?(%{} = summary) do
    model = Map.get(summary, "model") || Map.get(summary, :model)
    schema_contract = Map.get(summary, "schema_contract") || Map.get(summary, :schema_contract)
    rows = Map.get(summary, "rows") || Map.get(summary, :rows)

    is_list(rows) and
      (model == "artifact_only_timeline_lifecycle_state_summary" or
         schema_contract in [nil, "timeline_lifecycle_state_summary.v1"])
  end

  defp summary?(_summary), do: false
end
