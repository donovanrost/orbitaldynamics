defmodule OrbitalDynamics.CampaignEvidence.Families.ApprovalBoundary.RiskContext do
  @moduledoc """
  The risk-context declaration of the approval_boundary family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "",
      match: [
        %{"feedback_scope" => "approval_boundary"},
        %{"type" => "approval_boundary_pressure"}
      ],
      fields: [
        {"approval_boundary_ids", "approval_boundary"},
        {"approval_boundary_statuses", "approval_boundary_status"},
        {"approval_boundary_reasons", "approval_boundary_reason"},
        {"automation_boundaries", "automation_boundary"},
        {"execution_boundaries", "execution_boundary"},
        {"approval_boundary_import_classifications", "import_classification"},
        {"approval_boundary_required_operator_actions", "required_operator_action"},
        {"approval_boundary_required_authorities", "required_authority"},
        {"approval_boundary_policy_bundle_ids", "policy_bundle_id"},
        {"approval_boundary_rule_ids", "rule_id"},
        {"approval_boundary_feedback_sources", "feedback_source"},
        {"approval_boundary_feedback_scopes", "feedback_scope"},
        {"approval_boundary_feedback_keys", "feedback_key"},
        {"approval_boundary_trust_boundaries", "trust_boundary"}
      ]
    }
  end
end
