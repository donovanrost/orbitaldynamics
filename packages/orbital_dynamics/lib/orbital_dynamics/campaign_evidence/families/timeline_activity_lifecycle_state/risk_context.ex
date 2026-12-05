defmodule OrbitalDynamics.CampaignEvidence.Families.TimelineActivityLifecycleState.RiskContext do
  @moduledoc """
  The risk-context declaration of the timeline_activity_lifecycle_state family: which risk rows belong to it and which of their values a recommendation collects (see `Orbital.Lineage.Context`).
  """

  @doc "The declaration."
  def declaration do
    %{
      prefix: "timeline_activity_lifecycle_state_",
      match: [
        %{"type" => "timeline_activity_lifecycle_state_review"},
        %{"feedback_scope" => "timeline_activity_lifecycle_state"}
      ],
      fields: [
        {"activity_ids", "activity_id"},
        {"timeline_ids", "timeline_id"},
        {"planned_activity_ids", "planned_activity_id"},
        {"realized_activity_ids", "realized_activity_id"},
        {"planned_timeline_ids", "planned_timeline_id"},
        {"realized_timeline_ids", "realized_timeline_id"},
        {"transition_decisions", "transition_decision"},
        {"status_transition_decisions", "status_transition_decision"},
        {"approval_transition_decisions", "approval_transition_decision"},
        {"review_required_values", "review_required"},
        {"requires_operator_review_values", "requires_operator_review"},
        {"required_operator_actions", ["required_operator_action", "required_operator_actions"]},
        {"operator_action_reasons", ["operator_action_reasons"]},
        {"import_actions", "import_action"},
        {"invalid_activity_input_values", "invalid_activity_input"},
        {"invalid_activity_input_count_values", "invalid_activity_input_count"},
        {"invalid_activity_input_reasons", ["invalid_activity_input_reasons"]},
        {"planned_statuses", "planned_status"},
        {"realized_statuses", "realized_status"},
        {"planned_status_categories", "planned_status_category"},
        {"realized_status_categories", "realized_status_category"},
        {"planned_approval_statuses", "planned_approval_status"},
        {"realized_approval_statuses", "realized_approval_status"},
        {"planned_approval_categories", "planned_approval_category"},
        {"realized_approval_categories", "realized_approval_category"},
        {"planned_locked_values", "planned_locked"},
        {"realized_locked_values", "realized_locked"},
        {"planned_executed_values", "planned_executed"},
        {"realized_executed_values", "realized_executed"},
        {"status_transitions", "status_transition"},
        {"approval_transitions", "approval_transition"},
        {"planned_protection_decisions", "planned_protection_decision"},
        {"realized_protection_decisions", "realized_protection_decision"},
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
