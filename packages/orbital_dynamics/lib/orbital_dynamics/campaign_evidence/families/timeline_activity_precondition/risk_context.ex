defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityPrecondition.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_activity_precondition family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_activity_precondition_",
      match: [
        %{"type" => "timeline_activity_precondition_review"},
        %{"feedback_scope" => "timeline_activity_precondition"}
      ],
      fields: [
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"activity_types", "activity_type"},
        {"statuses", "precondition_status"},
        {"blocked_count_values", "blocked_precondition_count"},
        {"review_count_values", "review_precondition_count"},
        {"blocked_types", ["blocked_precondition_types"]},
        {"review_types", ["review_precondition_types"]},
        {"dependency_activity_ids", ["dependency_activity_ids"]},
        {"dependency_timeline_ids", ["dependency_timeline_ids"]},
        {"exclusive_with_activity_ids", ["exclusive_with_activity_ids"]},
        {"exclusive_with_timeline_ids", ["exclusive_with_timeline_ids"]},
        {"duplicate_dependency_activity_ids", ["duplicate_dependency_activity_ids"]},
        {"duplicate_dependency_timeline_ids", ["duplicate_dependency_timeline_ids"]},
        {"duplicate_exclusivity_activity_ids", ["duplicate_exclusivity_activity_ids"]},
        {"duplicate_exclusivity_timeline_ids", ["duplicate_exclusivity_timeline_ids"]},
        {"allow_overlap_values", "allow_overlap"},
        {"invalid_activity_input_values", "invalid_activity_input"},
        {"invalid_activity_input_reasons", "invalid_activity_input_reason"},
        {"required_operator_actions", "required_operator_action"},
        {"requires_operator_review_values", "requires_operator_review"},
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
