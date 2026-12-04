defmodule OrbitalDynamics.CandidateRefresh.SourceReports.TimelineIntegrityCollection do
  @moduledoc false

  # timeline_integrity_report.v1 reports: direct reports and result artifacts
  # with their nested reports. Unlike the summary families, the artifact
  # itself inherits its trust boundary too.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  @report_keys ["source_timeline_integrity_report", "timeline_integrity_report"]

  def reports(refresh, source_result_artifacts_fun, inherit_fun) do
    Collection.reports(refresh, source_result_artifacts_fun, inherit_fun,
      direct: Collection.direct_paths(@report_keys),
      result_artifact: [:artifact | @report_keys],
      entries: :lists,
      report?: &report?/1
    )
  end

  defp report?(%{} = report) do
    rows = Map.get(report, "rows") || Map.get(report, :rows)
    schema_contract = Map.get(report, "schema_contract") || Map.get(report, :schema_contract)

    is_list(rows) and schema_contract in [nil, "timeline_integrity_report.v1"]
  end

  defp report?(_report), do: false
end
