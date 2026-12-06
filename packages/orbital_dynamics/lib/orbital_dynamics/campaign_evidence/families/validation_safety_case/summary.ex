defmodule OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.Summary do
  @moduledoc """
  The summary declaration of the `validation_safety_case_summary.v2` summaries of a candidate
  refresh (see `Orbital.Lineage.Summary`). `__MODULE__.Report` reads the evidence rows of one
  summary, falling back to its aggregate fields.
  """

  alias __MODULE__.Report

  # Evidence rows with a status, as {summary field (also the summaries' own count field), status}.
  @status_counts [
    {"accepted_evidence_count", "accepted_for_use"},
    {"review_required_evidence_count", "review_required"},
    {"blocked_evidence_count", "blocked"}
  ]

  # Counts summed over evidence rows, else taken from the summary.
  @evidence_field_counts ~w(
    model_accepted_count model_review_required_count model_blocked_count unknown_model_count
    readiness_review_required_count readiness_blocked_count ready_for_import_count
    quality_gate_review_count quality_gate_blocked_count schema_error_count schema_warning_count
    schema_validation_report_count schema_validation_failed_report_count fixture_passed_count
    fixture_failed_count
  )

  @doc "The summary declaration."
  def declaration do
    %{
      header: %{
        contract: {:constant, "validation_safety_case_summary.v2"},
        trust: :report,
        counts: false
      },
      steps: [
        {:fields,
         [
           {"row_count", :sum_count, &Report.evidence_count/1},
           {"status_counts", :count_maps, {:token, "status"}},
           {"evidence_status_counts", :count_maps, &Report.evidence_status_counts/1},
           {"input_contract_counts", :count_maps, &Report.input_contract_counts/1},
           {"evidence_refs_by_status", :string_lists, &Report.refs_by(&1, "status")},
           {"evidence_refs_by_contract", :string_lists, &Report.refs_by(&1, "schema_contract")}
         ] ++
           for(
             {field, status} <- @status_counts,
             do: {field, :sum_count, &Report.evidence_status_count(&1, status, field)}
           ) ++
           for(
             field <- @evidence_field_counts,
             do: {field, :sum_count, &Report.evidence_field_count(&1, field)}
           )}
      ]
    }
  end
end
