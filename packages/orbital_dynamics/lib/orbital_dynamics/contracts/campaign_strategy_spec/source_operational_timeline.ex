defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceOperationalTimeline do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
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
    field :source_window_id, :string
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :activity_context, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)
  field :allow_overlap, :boolean
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :attitude_error_deg, :number
  field :attitude_mode, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_status, :string
  field :attitude_target_id, :stable_id
  field :blocked_precondition_count, :integer, min: 0
  field :blocked_precondition_types, list_of(:string)
  field :scheduler_handoff_status, enum(["invalid", "missing", "not_applicable", "present"])
  field :scheduler_handoff_type, :string
  field :command_authority_status, :string
  field :command_authorized, :boolean
  field :command_safety_checked, :boolean
  field :command_safety_status, :string
  field :command_window_id, :stable_id
  field :command_window_type, :string
  field :cooldown_duration_s, :number, min: 0.0
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_order_violation_activity_ids, list_of(:stable_id)
  field :direction, :string
  field :duplicate_dependency_activity_ids, list_of(:stable_id)
  field :duplicate_dependency_timeline_ids, list_of(:stable_id)
  field :duplicate_exclusivity_activity_ids, list_of(:stable_id)
  field :duplicate_exclusivity_timeline_ids, list_of(:stable_id)
  field :ends_at_s, :number
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusivity_group, :string
  field :exclusivity_violation_activity_ids, list_of(:stable_id)
  field :exclusivity_violation_group, :string
  field :exclusivity_violation_timeline_ids, list_of(:stable_id)
  field :execution_boundary, enum(["planned_not_commanded"])
  field :ground_station_id, :string
  field :missing_dependency_activity_ids, list_of(:stable_id)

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
  field :pitch_deg, :number
  field :precondition_status, enum(["blocked", "clear", "review_required"])

  field :preconditions, list_of(:object) do
    field :type,
          :string,
          required: true

    field :status, enum(["blocked", "clear", "review_required"]), required: true
    field :field, :string, required: true
    field :reason, :string, required: true
    field :value, :json_term, schema: %{"type" => ["string", "number", "boolean", "object"]}
  end

  field :required_authority, :string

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

  field :review_precondition_count, :integer, min: 0
  field :review_precondition_types, list_of(:string)
  field :roll_deg, :number
  field :scenario_id, :stable_id
  field :schedule_conflict_status, :string
  field :self_dependency_activity_ids, list_of(:stable_id)
  field :self_dependency_timeline_ids, list_of(:stable_id)
  field :setup_duration_s, :number, min: 0.0
  field :source_station_calendar_entry, :map, schema: %{"additionalProperties" => true}

  field :source_station_calendar_overlaps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :source_window_id, :string
  field :source_window_type, :string
  field :starts_at_s, :number
  field :station_availability, :string
  field :station_calendar_ambiguous_entry_count, :integer, min: 0
  field :station_calendar_ambiguous_entry_ids, list_of(:stable_id)
  field :station_calendar_directions, list_of(:string)
  field :station_calendar_entry_ambiguous, :boolean
  field :station_calendar_entry_id, :stable_id
  field :station_calendar_overlap_availabilities, list_of(:string)
  field :station_calendar_overlap_count, :integer, min: 0
  field :station_calendar_overlap_entry_ids, list_of(:stable_id)
  field :station_calendar_provider_entry_id, :stable_id
  field :station_calendar_provider_id, :stable_id
  field :station_calendar_reservation_expires_at_s, list_of(:number)
  field :station_calendar_reservation_ids, list_of(:stable_id)
  field :station_calendar_reservation_overlap_count, :integer, min: 0
  field :station_calendar_reservation_statuses, list_of(:string)
  field :station_calendar_reserved_by, list_of(:string)
  field :station_calendar_status, :string
  field :station_calendar_trust_boundary_status, :string
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_match_status, :string
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :superseded_operator_action_reason, :string
  field :superseded_required_operator_action, :string
  field :target_id, :string
  field :telemetry_confirmation_required, :boolean
  field :telemetry_confirmation_status, :string
  field :timeline_integrity_issue_count, :integer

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

  field :timeline_integrity_issues,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.TimelineIntegrityIssues)
        )

  field :timeline_integrity_status, :string
  field :yaw_deg, :number
end
