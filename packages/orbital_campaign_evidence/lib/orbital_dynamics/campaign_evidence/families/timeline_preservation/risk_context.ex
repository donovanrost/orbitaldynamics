defmodule OrbitalDynamics.CampaignEvidence.Families.TimelinePreservation.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_preservation family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_preservation_",
      match: [
        %{"type" => "timeline_preservation_review"},
        %{"feedback_scope" => "timeline_preservation"}
      ],
      fields: [
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"statuses", "timeline_preservation_status"},
        {"requires_preservation_values", "requires_preservation"},
        {"requires_operator_review_values", "requires_operator_review"},
        {"protection_decisions", "protection_decision"},
        {"protection_categories", "protection_category"},
        {"protection_reasons", "protection_reason"},
        {"preserve_activity_count_values", "preserve_activity_count"},
        {"review_change_activity_count_values", "review_change_activity_count"},
        {"sensitive_activity_count_values", "preservation_sensitive_activity_count"},
        {"preserve_activity_ids", ["preserve_activity_ids"]},
        {"preserve_timeline_ids", ["preserve_timeline_ids"]},
        {"review_change_activity_ids", ["review_change_activity_ids"]},
        {"review_change_timeline_ids", ["review_change_timeline_ids"]},
        {"sensitive_activity_ids", ["preservation_sensitive_activity_ids"]},
        {"sensitive_timeline_ids", ["preservation_sensitive_timeline_ids"]},
        {"invalid_activity_input_values", "invalid_activity_input"},
        {"invalid_activity_input_reasons", "invalid_activity_input_reason"},
        {"required_operator_actions", "required_operator_action"},
        {"feedback_sources", "feedback_source"},
        {"feedback_scopes", "feedback_scope"},
        {"feedback_keys", "feedback_key"},
        {"trust_boundaries", "trust_boundary"},
        {"derivation_reasons", ["derivation_reasons"]},
        {"assumption_maps", "assumptions"}
      ]
    }
  end
end
