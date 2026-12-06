defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineIntegrity.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_integrity family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_integrity_",
      match: [
        %{["type", "risk_type"] => "timeline_integrity_issue"},
        %{"feedback_scope" => "timeline_integrity"}
      ],
      fields: [
        {"risk_types", ["type", "risk_type"]},
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"statuses", "timeline_integrity_status"},
        {"issue_count_values", "timeline_integrity_issue_count"},
        {"issue_types", ["timeline_integrity_issue_types"]},
        {"issue_maps", "timeline_integrity_issues"},
        {"missing_dependency_activity_ids", ["missing_dependency_activity_ids"]},
        {"missing_dependency_timeline_ids", ["missing_dependency_timeline_ids"]},
        {"dependency_cycle_activity_ids", ["dependency_cycle_activity_ids"]},
        {"dependency_cycle_timeline_ids", ["dependency_cycle_timeline_ids"]},
        {"dependency_order_violation_activity_ids", ["dependency_order_violation_activity_ids"]},
        {"dependency_order_violation_timeline_ids", ["dependency_order_violation_timeline_ids"]},
        {"exclusivity_violation_activity_ids", ["exclusivity_violation_activity_ids"]},
        {"exclusivity_violation_timeline_ids", ["exclusivity_violation_timeline_ids"]},
        {"exclusivity_violation_groups", "exclusivity_violation_group"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
