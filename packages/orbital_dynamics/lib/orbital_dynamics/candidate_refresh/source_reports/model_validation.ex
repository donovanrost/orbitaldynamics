defmodule OrbitalDynamics.CandidateRefresh.SourceReports.ModelValidation do
  @moduledoc false

  # model_acceptance_report.v1 reports and validation_safety_case_summary.v1 summaries.

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Collection

  import Collection, only: [field: 2]

  @acceptance_count_keys [
    "model_count",
    "accepted_count",
    "review_required_count",
    "blocked_count",
    "unknown_model_count",
    "validation_level_counts",
    "model_ids_by_status",
    "model_ids_by_validation_level",
    "model_ids_by_intended_use"
  ]

  @safety_case_count_keys [
    "evidence_count",
    "evidence_status_counts",
    "evidence_refs_by_status",
    "evidence_refs_by_contract",
    "blocked_evidence_count",
    "review_required_evidence_count",
    "accepted_evidence_count"
  ]

  def model_acceptance_reports(
        refresh,
        source_result_artifacts_fun,
        inherit_result_artifact_trust_boundary_fun
      ) do
    Collection.reports(
      refresh,
      source_result_artifacts_fun,
      inherit_result_artifact_trust_boundary_fun,
      direct:
        Collection.direct_paths(["source_model_acceptance_report", "model_acceptance_report"]),
      result_artifact: [:artifact, "source_model_acceptance_report", "model_acceptance_report"],
      entries: :lists,
      report?: &model_acceptance_report?/1
    )
  end

  def validation_safety_case_summaries(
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
          "source_validation_safety_case_summary",
          "validation_safety_case_summary"
        ]),
      result_artifact: [
        :artifact,
        "source_validation_safety_case_summary",
        "validation_safety_case_summary"
      ],
      entries: :lists,
      report?: &validation_safety_case_summary?/1
    )
  end

  defp model_acceptance_report?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    intended_use = field(report, :intended_use)
    status = field(report, :status)
    has_acceptance_counts? = Enum.any?(@acceptance_count_keys, &Map.has_key?(report, &1))

    schema_contract in [nil, "model_acceptance_report.v1"] and
      (intended_use not in [nil, ""] or status not in [nil, ""] or has_acceptance_counts?)
  end

  defp model_acceptance_report?(_report), do: false

  defp validation_safety_case_summary?(%{} = report) do
    schema_contract = field(report, :schema_contract)
    status = field(report, :status)
    has_safety_case_counts? = Enum.any?(@safety_case_count_keys, &Map.has_key?(report, &1))

    schema_contract in [nil, "validation_safety_case_summary.v1"] and
      (status not in [nil, ""] or has_safety_case_counts?)
  end

  defp validation_safety_case_summary?(_report), do: false
end
