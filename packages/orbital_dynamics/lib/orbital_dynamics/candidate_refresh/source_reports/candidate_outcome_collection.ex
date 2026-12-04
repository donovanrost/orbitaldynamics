defmodule OrbitalDynamics.CandidateRefresh.SourceReports.CandidateOutcomeCollection do
  @moduledoc false

  # candidate_diff_report.v1 and candidate_rejection_report.v1 reports.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  import Collection, only: [field: 2]

  def candidate_diff_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      direct: Collection.direct_paths(["source_candidate_diff_report", "candidate_diff_report"]),
      result_artifact: [:artifact, "source_candidate_diff_report", "candidate_diff_report"],
      entries: :lists,
      report?: &candidate_diff_report?/1
    )
  end

  def candidate_rejection_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      direct:
        Collection.direct_paths([
          "source_candidate_rejection_report",
          "candidate_rejection_report"
        ]),
      result_artifact: [
        :artifact,
        "source_candidate_rejection_report",
        "candidate_rejection_report"
      ],
      entries: :lists,
      report?: &candidate_rejection_report?/1
    )
  end

  defp candidate_diff_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)

    rows = [
      field(report, :retained_candidates),
      field(report, :new_candidates),
      field(report, :invalidated_candidates)
    ]

    Enum.any?(rows, &is_list/1) and schema_contract in [nil, "candidate_diff_report.v1"]
  end

  defp candidate_diff_report?(_report), do: false

  defp candidate_rejection_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    rows = field(report, :rows)

    is_list(rows) and schema_contract in [nil, "candidate_rejection_report.v1"]
  end

  defp candidate_rejection_report?(_report), do: false
end
