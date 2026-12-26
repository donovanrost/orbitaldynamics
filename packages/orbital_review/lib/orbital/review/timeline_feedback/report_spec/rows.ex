defmodule Orbital.Review.TimelineFeedback.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  @planned_activity_schema_path Path.join(__DIR__, "planned_activity.schema.json")
  @external_resource @planned_activity_schema_path
  @planned_activity_schema @planned_activity_schema_path
                           |> Orbital.Artifact.Patterns.read_schema!()

  @realized_activity_schema_path Path.join(__DIR__, "realized_activity.schema.json")
  @external_resource @realized_activity_schema_path
  @realized_activity_schema @realized_activity_schema_path
                            |> Orbital.Artifact.Patterns.read_schema!()

  field :activity_id, :stable_id, required: true

  field :status, enum({Orbital.Timeline.Feedback, :capabilities, [], :report_statuses}),
    required: true

  field :actual_data_rate_throughput_derivation, :object do
    field :actual_data_rate_mb_s, :number
    field :actual_data_rate_mbps, :number
    field :actual_throughput_mb, :number
    field :derivation, :string
    field :duration_s, :number
    field :rate_unit, :string
  end

  field :actual_data_volume_mb, :number
  field :actual_ends_at_s, :number
  field :actual_starts_at_s, :number
  field :actual_throughput_mb, :number
  field :antenna_available, :boolean
  field :antenna_available_match_status, :string
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :attitude_error_deg, :number
  field :attitude_mode, :string
  field :attitude_mode_match_status, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_status, :string
  field :attitude_target_id, :stable_id
  field :attitude_target_match_status, :string
  field :battery_capacity_wh, :number
  field :battery_energy_generated_wh, :number, min: 0.0
  field :battery_energy_used_wh, :number
  field :battery_state_of_charge, :number, min: 0.0, max: 1.0
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :blur_score_delta, :number

  field :scheduler_handoff_status,
        enum({Orbital.Review.OperatorReview, :capabilities, [], :scheduler_handoff_statuses})

  field :scheduler_handoff_type, :string
  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_fraction_max, :number, min: 0.0, max: 1.0
  field :capacity_fraction_min, :number, min: 0.0, max: 1.0
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :cloud_cover_fraction_delta, :number
  field :collection_ids, list_of(:stable_id)
  field :command_authority_status, :string
  field :command_authority_status_match_status, :string
  field :command_authorized, :boolean
  field :command_authorized_match_status, :string
  field :command_result, :string
  field :command_safety_checked, :boolean
  field :command_safety_checked_match_status, :string
  field :command_safety_status, :string
  field :command_safety_status_match_status, :string
  field :command_success, :boolean
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :completed_fraction, :number, min: 0.0, max: 1.0
  field :contact_success, :boolean
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :degraded, :boolean
  field :degraded_match_status, :string
  field :delta_v_match_status, :string
  field :dependency_activity_ids, list_of(:stable_id)
  field :dependency_timeline_ids, list_of(:stable_id)
  field :direction, :string
  field :direction_match_status, :string
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :end_delta_s, :number
  field :exclusive_with_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :execution_uncertainty_status, :string

  field :feedback_kind,
        enum({Orbital.Timeline.Feedback, :capabilities, [], :feedback_kinds})

  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :ground_station_id, :stable_id
  field :ground_station_match_status, :string
  field :has_scheduler_handoff, :boolean
  field :identity_match_status, :string
  field :identity_mismatch_count, :integer
  field :identity_mismatch_fields, list_of(:string)
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_score_delta, :number
  field :image_quality_source, :string
  field :image_quality_status, :string
  field :image_quality_status_match_status, :string
  field :instrument_ids, list_of(:stable_id)
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_match_status, :string
  field :lighting_condition_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :lighting_detail_model, :string
  field :maneuver_result, :string
  field :maneuver_success, :boolean
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string

  field :match_strategy,
        enum({Orbital.Timeline.Feedback, :capabilities, [], :match_strategies})

  field :mode, :string
  field :mode_match_status, :string
  field :observation_success, :boolean
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :operational_feedback_excluded, :boolean
  field :operational_feedback_exclusion_reason, :string
  field :operational_feedback_status, :string
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :payload_available, :boolean
  field :payload_available_match_status, :string
  field :payload_ids, list_of(:stable_id)
  field :pitch_delta_deg, :number
  field :planned_activity, :map, schema: @planned_activity_schema
  field :planned_antenna_available, :boolean
  field :planned_attitude_mode, :string
  field :planned_attitude_target_id, :stable_id
  field :planned_bit_error_rate, :number, min: 0.0, max: 1.0
  field :planned_blur_score, :number, min: 0.0, max: 1.0
  field :planned_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :planned_command_authority_status, :string
  field :planned_command_authorized, :boolean
  field :planned_command_safety_checked, :boolean
  field :planned_command_safety_status, :string
  field :planned_degraded, :boolean
  field :planned_delta_v_km_s, vector(3)
  field :planned_delta_v_magnitude_km_s, :number
  field :planned_direction, :string
  field :planned_eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :planned_eclipse_overlap_s, :number
  field :planned_ends_at_s, :number
  field :planned_estimated_throughput_mb, :number
  field :planned_frame_loss_rate, :number, min: 0.0, max: 1.0
  field :planned_ground_station_id, :stable_id
  field :planned_image_quality_score, :number, min: 0.0, max: 1.0
  field :planned_image_quality_status, :string
  field :planned_lighting_condition, :string
  field :planned_mode, :string
  field :planned_operator_action, :string
  field :planned_operator_action_reason, :string
  field :planned_packet_loss_rate, :number, min: 0.0, max: 1.0
  field :planned_payload_available, :boolean
  field :planned_pitch_deg, :number
  field :planned_protection_category, :string

  field :planned_protection_decision,
        enum({Orbital.Timeline.Feedback, :capabilities, [], :planned_protection_decisions})

  field :planned_protection_reason, :string
  field :planned_required_authority, :string
  field :planned_roll_deg, :number
  field :planned_source_window_id, :stable_id
  field :planned_spacecraft_available, :boolean
  field :planned_starts_at_s, :number
  field :planned_status, :string
  field :planned_target_id, :stable_id
  field :planned_timeline_id, :stable_id
  field :planned_type, :string
  field :planned_yaw_deg, :number
  field :product_ids, list_of(:stable_id)
  field :realized_activity, :map, schema: @realized_activity_schema

  field :realized_activity_context,
        nested(Orbital.Review.TimelineFeedback.ReportSpec.RealizedActivityContext)

  field :realized_activity_id, :stable_id
  field :realized_adapter, :string
  field :realized_adapter_version, :string
  field :realized_antenna_available, :boolean
  field :realized_attitude_mode, :string
  field :realized_attitude_target_id, :stable_id
  field :realized_bit_error_rate, :number, min: 0.0, max: 1.0
  field :realized_blur_score, :number, min: 0.0, max: 1.0
  field :realized_cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :realized_command_authority_status, :string
  field :realized_command_authorized, :boolean
  field :realized_command_safety_checked, :boolean
  field :realized_command_safety_status, :string
  field :realized_degraded, :boolean
  field :realized_direction, :string
  field :realized_eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :realized_eclipse_overlap_s, :number
  field :realized_external_id, :string
  field :realized_frame_loss_rate, :number, min: 0.0, max: 1.0
  field :realized_ground_station_id, :stable_id
  field :realized_image_quality_score, :number, min: 0.0, max: 1.0
  field :realized_image_quality_status, :string
  field :realized_ingested_at, :string
  field :realized_lighting_condition, :string
  field :realized_mode, :string
  field :realized_packet_loss_rate, :number, min: 0.0, max: 1.0
  field :realized_payload_available, :boolean
  field :realized_pitch_deg, :number
  field :realized_provenance, :map
  field :realized_provider, :string
  field :realized_received_at, :string
  field :realized_required_authority, :string
  field :realized_roll_deg, :number
  field :realized_schema_contract, :string
  field :realized_source, :map
  field :realized_source_window_id, :stable_id
  field :realized_spacecraft_available, :boolean

  field :realized_status,
        enum([
          "invalid",
          "completed",
          "executed",
          "partial",
          "missed",
          "failed",
          "delayed",
          "canceled",
          "cancelled",
          "rejected"
        ])

  field :realized_statuses,
        list_of(
          enum([
            "invalid",
            "completed",
            "executed",
            "partial",
            "missed",
            "failed",
            "delayed",
            "canceled",
            "cancelled",
            "rejected"
          ])
        )

  field :realized_timeline_id, :stable_id
  field :realized_trust_boundary, :string
  field :realized_type, :string
  field :realized_yaw_deg, :number
  field :reason, :string
  field :required_authority, :string
  field :required_authority_match_status, :string
  field :roll_delta_deg, :number

  field :source_activity_context,
        nested(Orbital.Review.TimelineFeedback.ReportSpec.RealizedActivityContext)

  field :source_protection_decision, :object do
    field :activity_id, :stable_id
    field :approval_status, :string
    field :approved, :boolean
    field :invalid_activity_input, :boolean
    field :invalid_activity_input_reason, :string
    field :locked, :boolean
    field :protection_category, :string
    field :protection_decision, :string
    field :reason, :string
    field :status, :string
    field :timeline_id, :stable_id

    field :timeline_identity, :object do
      field :activity_id, :stable_id
      field :activity_type, :string
      field :scenario_id, :stable_id
      field :source_window_id, :stable_id
      field :subject_id, :string
      field :timeline_id, :stable_id
    end
  end

  field :source_station_calendar_entry, :map, schema: %{"additionalProperties" => true}

  field :source_station_calendar_overlaps, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :source_window_id, :string
  field :source_window_ids, list_of(:stable_id)
  field :source_window_match_status, :string
  field :source_window_type, :string
  field :spacecraft_available, :boolean
  field :spacecraft_available_match_status, :string
  field :start_delta_s, :number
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

  field :status_transition, :object do
    field :field, :string
    field :from, :string
    field :from_category, :string
    field :operator_action_reason, :string
    field :requires_operator_review, :boolean
    field :to, :string
    field :to_category, :string
    field :transition_category, :string
    field :transition_type, enum(["added", "removed", "changed"])
  end

  field :target_id, :stable_id
  field :target_match_status, :string
  field :thermal_margin_c, :number
  field :throughput_completion_fraction, :number, min: 0.0, max: 1.0
  field :throughput_delta_mb, :number

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :yaw_delta_deg, :number
end
