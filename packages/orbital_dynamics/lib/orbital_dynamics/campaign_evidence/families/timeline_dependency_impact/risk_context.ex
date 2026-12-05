defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineDependencyImpact.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_dependency_impact family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_dependency_impact_",
      match: [
        %{"type" => "timeline_dependency_impact"},
        %{"feedback_scope" => "timeline_dependency_impact"}
      ],
      fields: [
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"scopes", "dependency_impact_scope"},
        {"statuses", "dependency_impact_status"},
        {"required_operator_actions", "required_operator_action"},
        {"operator_action_reasons", "operator_action_reason"},
        {"dependency_activity_ids", ["dependency_activity_ids"]},
        {"dependency_timeline_ids", ["dependency_timeline_ids"]},
        {"exclusive_with_activity_ids", ["exclusive_with_activity_ids"]},
        {"exclusive_with_timeline_ids", ["exclusive_with_timeline_ids"]},
        {"impacted_dependency_activity_ids", ["impacted_dependency_activity_ids"]},
        {"impacted_dependency_timeline_ids", ["impacted_dependency_timeline_ids"]},
        {"impacted_exclusive_with_activity_ids", ["impacted_exclusive_with_activity_ids"]},
        {"impacted_exclusive_with_timeline_ids", ["impacted_exclusive_with_timeline_ids"]},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]}
      ]
    }
  end
end
