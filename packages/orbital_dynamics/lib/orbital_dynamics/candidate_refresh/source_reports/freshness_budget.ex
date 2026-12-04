defmodule OrbitalDynamics.CandidateRefresh.SourceReports.FreshnessBudget do
  @moduledoc false

  # freshness_report.v1 and refresh_budget_report.v1 reports.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  import Collection, only: [field: 2]

  @budget_count_keys [
    "input_candidate_count",
    "kept_candidate_count",
    "dropped_candidate_count",
    "max_candidate_activities"
  ]

  def freshness_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      direct: Collection.direct_paths(["source_freshness_report", "freshness_report"]),
      result_artifact: [:artifact, "source_freshness_report", "freshness_report"],
      entries: :lists,
      report?: &freshness_report?/1
    )
  end

  def refresh_budget_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      direct: Collection.direct_paths(["source_refresh_budget_report", "refresh_budget_report"]),
      result_artifact: [:artifact, "source_refresh_budget_report", "refresh_budget_report"],
      entries: :lists,
      report?: &refresh_budget_report?/1
    )
  end

  defp freshness_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    status = field(report, :status)
    freshness_status = field(report, :freshness_status)

    (status not in [nil, ""] or freshness_status not in [nil, ""]) and
      schema_contract in [nil, "freshness_report.v1"]
  end

  defp freshness_report?(_report), do: false

  defp refresh_budget_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    has_budget_counts? = Enum.any?(@budget_count_keys, &Map.has_key?(report, &1))

    has_budget_counts? and schema_contract in [nil, "refresh_budget_report.v1"]
  end

  defp refresh_budget_report?(_report), do: false
end
