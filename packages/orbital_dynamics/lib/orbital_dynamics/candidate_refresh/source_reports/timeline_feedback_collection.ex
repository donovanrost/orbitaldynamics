defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineFeedbackCollection do
  @moduledoc false

  # Timeline feedback reports are single maps: lists are not expanded,
  # mission state copies of root reports are dropped, and result artifacts
  # contribute themselves and their nested maps, which inherit the artifact's
  # trust boundary (Collection.inherit_trust_boundary/2, keyword lists kept).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @report_keys ["source_timeline_feedback_report", "timeline_feedback_report"]

  def reports(refresh, source_result_artifacts_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, &inherit_trust_boundary/2,
      direct: Collection.direct_paths(@report_keys),
      mission_state_copies: :drop,
      result_artifact: [:artifact_as_is | @report_keys],
      entries: &entries/2,
      keyword_lists: :lists,
      report?: &report?/1
    )
  end

  defp entries(path, value) do
    Collection.map_entries(path, value, fn entry_path, entry_value ->
      Collection.report_entry(entry_path, entry_value, :lists, &report?/1)
    end)
  end

  defp inherit_trust_boundary(%{} = report, artifact),
    do: Collection.inherit_trust_boundary(report, artifact)

  defp inherit_trust_boundary(value, _artifact), do: value

  defp report?(%{} = report), do: is_list(Map.get(report, "rows") || Map.get(report, :rows))
  defp report?(_report), do: false
end
