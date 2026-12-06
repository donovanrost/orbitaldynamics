defmodule OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.SelectedActivities do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_id, :stable_id, required: true
  field :timeline_id, :stable_id, required: true
  field :activity_type, :string, required: true

  field :status,
        enum([
          "draft",
          "planned",
          "approved",
          "delayed",
          "invalid",
          "executing",
          "completed",
          "partial",
          "executed",
          "missed",
          "failed",
          "canceled",
          "cancelled",
          "rejected",
          "auto_approvable",
          "locked",
          "pending",
          "operator_review_required",
          "not_evaluated",
          "blocked_by_policy",
          "not_required"
        ]),
        required: true

  field :approval_status,
        enum([
          "approved",
          "auto_approvable",
          "locked",
          "pending",
          "operator_review_required",
          "not_evaluated",
          "blocked_by_policy",
          "not_required",
          "rejected"
        ]),
        required: true

  field :locked, :boolean, required: true
  field :has_source_window, :boolean, required: true
  field :has_scheduler_handoff, :boolean, required: true

  field :timeline_identity, :object, required: true do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :activity_context, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)
  field :allow_overlap, :boolean
  field :approved, :boolean
  field :scheduler_handoff_status, enum(["invalid", "missing", "not_applicable", "present"])
  field :command_window_id, :string
  field :command_window_type, :string
  field :dependency_cycle_activity_ids, list_of(:stable_id)
  field :dependency_cycle_timeline_ids, list_of(:stable_id)
  field :dependency_order_violation_activity_ids, list_of(:stable_id)
  field :dependency_order_violation_timeline_ids, list_of(:stable_id)
  field :duplicate_dependency_activity_ids, list_of(:stable_id)
  field :duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :duplicate_exclusivity_timeline_ids, list_of(:stable_id)
  field :ends_at_s, :number
  field :exclusivity_violation_activity_ids, list_of(:stable_id)
  field :exclusivity_violation_timeline_ids, list_of(:stable_id)
  field :execution_boundary, enum(["planned_not_commanded"])
  field :missing_dependency_activity_ids, list_of(:stable_id)
  field :missing_dependency_timeline_ids, list_of(:stable_id)

  field :operational_kind,
        enum([
          "activity",
          "attitude",
          "coast",
          "command",
          "contact",
          "health_check",
          "maneuver",
          "observation"
        ])

  field :operator_action_reason, :string
  field :protection_category, :string
  field :protection_decision, :string
  field :protection_reason, :string

  field :required_operator_action,
        enum([
          "monitor_activity",
          "none_locked_activity",
          "none_terminal_activity",
          "prepare_scheduler_handoff",
          "resolve_blocked_activity",
          "resolve_contact_conflict",
          "resolve_rejected_activity",
          "review_activity_approval",
          "review_command_contact",
          "review_duplicate_timeline_identity",
          "review_invalid_activity_input",
          "review_invalid_scheduler_handoff",
          "review_terminal_activity_exception",
          "review_timeline_integrity"
        ])

  field :self_dependency_activity_ids, list_of(:stable_id)
  field :self_dependency_timeline_ids, list_of(:stable_id)
  field :starts_at_s, :number
  field :target_id, :stable_id
  field :timeline_integrity_issue_count, :integer, min: 0

  field :timeline_integrity_issue_types,
        list_of(
          enum([
            "dependency_cycle",
            "dependency_order_violation",
            "duplicate_dependency_activity",
            "duplicate_dependency_timeline",
            "duplicate_exclusivity_activity",
            "duplicate_exclusivity_timeline",
            "exclusivity_group_overlap",
            "exclusivity_overlap",
            "invalid_activity_input",
            "missing_dependency_activity",
            "missing_dependency_timeline",
            "self_dependency_activity",
            "self_dependency_timeline"
          ])
        )

  field :timeline_integrity_issues, list_of(:map)
  field :timeline_integrity_status, :string
end
