defmodule Orbital.ReplanningEvidence.ValidationSafetyCasePressureEvents do
  @moduledoc false

  alias Orbital.ReplanningEvidence.PressureEvent
  alias Orbital.ReplanningEvidence.ValidationSafetyCaseSourceReports

  @fields ~w(report_id validation_safety_case_status evidence_status input_contract
             input_contracts evidence_ref evidence_count accepted_evidence_count
             review_required_evidence_count blocked_evidence_count schema_error_count
             schema_warning_count model_blocked_count quality_gate_review_count
             quality_gate_blocked_count evidence_status_counts evidence_refs_by_status
             evidence_refs_by_contract source_validation_safety_case_evidence
             source_validation_safety_case_summary)

  def pressure_branch(row, source_path, index),
    do: PressureEvent.branch(spec(), row, source_path, index)

  def pressure_event(row, source_path), do: PressureEvent.event(spec(), row, source_path)

  def reviewable?(row),
    do:
      row["evidence_status"] in ["review_required", "blocked"] or
        row["validation_safety_case_status"] in ["review_required", "blocked"]

  def pressure_branches_from_sources(sources),
    do: PressureEvent.branches_from_sources(spec(), sources)

  defp spec do
    %{
      type: "validation_safety_case_pressure",
      scope: "validation_safety_case",
      reason: "validation_safety_case_review",
      reviewable: &reviewable?/1,
      fields: @fields,
      extra: &%{"required_operator_action" => pressure_action(&1)},
      key: ["evidence_ref", "input_contract", "report_id"],
      identity: ["evidence_ref", "input_contract", "report_id", "evidence_status"],
      prefixes:
        {"derived_validation_safety_case_pressure_", "Derived validation safety-case review "},
      rows: &ValidationSafetyCaseSourceReports.pressure_rows/1
    }
  end

  defp pressure_action(%{"evidence_status" => "blocked"}),
    do: "review_blocked_validation_safety_case"

  defp pressure_action(%{"validation_safety_case_status" => "blocked"}),
    do: "review_blocked_validation_safety_case"

  defp pressure_action(_row), do: "review_validation_safety_case"
end
