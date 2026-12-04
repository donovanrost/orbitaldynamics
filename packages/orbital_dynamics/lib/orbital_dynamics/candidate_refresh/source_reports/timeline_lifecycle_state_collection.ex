defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineLifecycleStateCollection do
  @moduledoc false

  # timeline_lifecycle_state_summary.v1 summaries: direct summaries, result
  # artifacts themselves and their nested summaries.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @summary_keys [
    "source_timeline_lifecycle_state_summary",
    "timeline_lifecycle_state_summary"
  ]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@summary_keys),
      result_artifact: [:artifact_as_is | @summary_keys],
      entries: :lists,
      report?: &summary?/1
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
