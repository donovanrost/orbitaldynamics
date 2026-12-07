defmodule Orbital.ReplanningEvidence.ValidationSafetyCasePressureEvents do
  @moduledoc false

  import Orbital.ReplanningEvidence.PressureSupport,
    only: [operator_review_trust_boundary: 1]

  alias Orbital.ReplanningEvidence.PressureSupport

  alias Orbital.Lineage.Branch

  alias Orbital.Artifact.Encoding

  alias Orbital.ReplanningEvidence.ValidationSafetyCaseSourceReports

  def pressure_branch(row, source_path, index) do
    row
    |> pressure_event(source_path)
    |> PressureSupport.event_branch(
      {"derived_validation_safety_case_pressure_", "Derived validation safety-case review "},
      source_path,
      fn -> pressure_identity(row, index) end
    )
  end

  def pressure_event(row, source_path) do
    if reviewable?(row) do
      %{
        "type" => "validation_safety_case_pressure",
        "report_id" => row["report_id"],
        "validation_safety_case_status" => row["validation_safety_case_status"],
        "evidence_status" => row["evidence_status"],
        "input_contract" => row["input_contract"],
        "input_contracts" => row["input_contracts"],
        "evidence_ref" => row["evidence_ref"],
        "evidence_count" => row["evidence_count"],
        "accepted_evidence_count" => row["accepted_evidence_count"],
        "review_required_evidence_count" => row["review_required_evidence_count"],
        "blocked_evidence_count" => row["blocked_evidence_count"],
        "schema_error_count" => row["schema_error_count"],
        "schema_warning_count" => row["schema_warning_count"],
        "model_blocked_count" => row["model_blocked_count"],
        "quality_gate_review_count" => row["quality_gate_review_count"],
        "quality_gate_blocked_count" => row["quality_gate_blocked_count"],
        "evidence_status_counts" => row["evidence_status_counts"],
        "evidence_refs_by_status" => row["evidence_refs_by_status"],
        "evidence_refs_by_contract" => row["evidence_refs_by_contract"],
        "required_operator_action" => pressure_action(row),
        "derivation_reasons" => ["validation_safety_case_review"],
        "feedback_source" => source_path,
        "feedback_scope" => "validation_safety_case",
        "feedback_key" =>
          row["evidence_ref"] || row["input_contract"] || row["report_id"] ||
            "validation_safety_case",
        "trust_boundary" => operator_review_trust_boundary(row),
        "source_validation_safety_case_evidence" => row["source_validation_safety_case_evidence"],
        "source_validation_safety_case_summary" => row["source_validation_safety_case_summary"]
      }
      |> Encoding.compact_map()
    end
  end

  def reviewable?(row),
    do:
      row["evidence_status"] in ["review_required", "blocked"] or
        row["validation_safety_case_status"] in ["review_required", "blocked"]

  def pressure_branches_from_sources(sources) do
    PressureSupport.branches_from_sources(
      sources,
      &ValidationSafetyCaseSourceReports.pressure_rows/1,
      &pressure_branch/3
    )
  end

  defp pressure_identity(row, index) do
    [
      row["evidence_ref"],
      row["input_contract"],
      row["report_id"],
      row["evidence_status"],
      index
    ]
    |> Enum.find(&(&1 not in [nil, ""]))
    |> Branch.fragment()
  end

  defp pressure_action(%{"evidence_status" => "blocked"}),
    do: "review_blocked_validation_safety_case"

  defp pressure_action(%{"validation_safety_case_status" => "blocked"}),
    do: "review_blocked_validation_safety_case"

  defp pressure_action(_row), do: "review_validation_safety_case"
end
