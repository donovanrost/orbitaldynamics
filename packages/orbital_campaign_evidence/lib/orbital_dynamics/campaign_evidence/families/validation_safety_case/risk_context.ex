defmodule OrbitalDynamics.CampaignEvidence.Families.ValidationSafetyCase.RiskContext do
  @moduledoc """
  The risk-context declaration of the validation_safety_case family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "validation_safety_case_",
      match: [
        %{"feedback_scope" => "validation_safety_case"},
        %{"type" => "validation_safety_case_pressure"}
      ],
      fields: [
        {"report_ids", "report_id"},
        {"statuses", "validation_safety_case_status"},
        {"evidence_statuses", "evidence_status"},
        {"input_contracts", ["input_contract", "input_contracts"]},
        {"evidence_refs", "evidence_ref"},
        {"evidence_count_values", "evidence_count"},
        {"accepted_evidence_count_values", "accepted_evidence_count"},
        {"review_required_evidence_count_values", "review_required_evidence_count"},
        {"blocked_evidence_count_values", "blocked_evidence_count"},
        {"model_blocked_count_values", "model_blocked_count"},
        {"quality_gate_review_count_values", "quality_gate_review_count"},
        {"quality_gate_blocked_count_values", "quality_gate_blocked_count"},
        {"schema_error_count_values", "schema_error_count"},
        {"schema_warning_count_values", "schema_warning_count"},
        {"evidence_status_count_maps", "evidence_status_counts"},
        {"evidence_refs_by_status", "evidence_refs_by_status"},
        {"evidence_refs_by_contract", "evidence_refs_by_contract"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
