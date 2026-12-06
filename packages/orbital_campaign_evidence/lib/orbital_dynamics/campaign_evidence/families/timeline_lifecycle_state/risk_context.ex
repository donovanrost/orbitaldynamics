defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineLifecycleState.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_lifecycle_state family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_lifecycle_state_",
      match: [
        %{"type" => "timeline_lifecycle_state_review"},
        %{"feedback_scope" => "timeline_lifecycle_state"}
      ],
      fields: [
        {"statuses", "timeline_lifecycle_state_status"},
        {"planned_activity_count_values", "planned_activity_count"},
        {"realized_activity_count_values", "realized_activity_count"},
        {"row_count_values", "row_count"},
        {"recordable_count_values", "recordable_count"},
        {"preserved_count_values", "preserved_count"},
        {"review_required_count_values", "review_required_count"},
        {"duplicate_identity_count_values", "duplicate_timeline_identity_count"},
        {"invalid_activity_input_count_values", "invalid_activity_input_count"},
        {"transition_decision_count_maps", "transition_decision_counts"},
        {"required_operator_action_count_maps", "required_operator_action_counts"},
        {"operator_action_reason_count_maps", "operator_action_reason_counts"},
        {"import_action_count_maps", "import_action_counts"},
        {"planned_status_category_count_maps", "planned_status_category_counts"},
        {"realized_status_category_count_maps", "realized_status_category_counts"},
        {"status_transition_category_count_maps", "status_transition_category_counts"},
        {"approval_transition_category_count_maps", "approval_transition_category_counts"},
        {"recordable_timeline_ids", ["recordable_timeline_ids"]},
        {"preserved_timeline_ids", ["preserved_timeline_ids"]},
        {"review_timeline_ids", ["review_timeline_ids"]},
        {"review_activity_ids", ["review_activity_ids"]},
        {"invalid_activity_input_ids", ["invalid_activity_input_ids"]},
        {"review_timeline_ids_by_required_operator_action",
         "review_timeline_ids_by_required_operator_action"},
        {"review_timeline_ids_by_operator_action_reason",
         "review_timeline_ids_by_operator_action_reason"},
        {"review_timeline_ids_by_status_transition_category",
         "review_timeline_ids_by_status_transition_category"},
        {"review_timeline_ids_by_approval_transition_category",
         "review_timeline_ids_by_approval_transition_category"},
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
