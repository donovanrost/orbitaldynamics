defmodule Orbital.Review.Families.OperationalTimeline.ReviewRows do
  @moduledoc """
  The operator review row of the operational timeline family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: requirement, rule_match, policy_decision, policy_escalation.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [non_empty_map: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn row, env ->
            review_id(["operational_timeline", row["timeline_id"], row["activity_id"], env.index])
          end}},
        {"review_type", {:const, "operational_timeline_review"}},
        {"source", {:env, :source}},
        {"subject_id", {:first, ["timeline_id", "activity_id"]}},
        {"approval_status",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.operational_timeline_approval_status(
              row
            )
          end}},
        {"source_approval_status", "approval_status"},
        {"action", "required_operator_action"},
        {"reason",
         {:first,
          ["operator_action_reason", {:const, "operational timeline row requires review"}]}},
        {"scheduler_handoff_provider",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
              row,
              "scheduler_handoff_provider",
              "provider"
            )
          end}},
        {"scheduler_handoff_adapter",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
              row,
              "scheduler_handoff_adapter",
              "adapter"
            )
          end}},
        {"scheduler_handoff_adapter_version",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
              row,
              "scheduler_handoff_adapter_version",
              "adapter_version"
            )
          end}},
        {"scheduler_handoff_trust_boundary",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
              row,
              "scheduler_handoff_trust_boundary",
              "trust_boundary"
            ) ||
              Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
                row,
                "scheduler_handoff_trust_boundary",
                ["provenance", "trust_boundary"]
              )
          end}},
        {"scheduler_handoff_provenance",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_scheduler_handoff_value(
              row,
              "scheduler_handoff_provenance",
              "provenance"
            )
          end}},
        {"contact_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_provider_result_value(
              row,
              "contact_result"
            )
          end}},
        {"command_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_provider_result_value(
              row,
              "command_result"
            )
          end}},
        {"observation_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_provider_result_value(
              row,
              "observation_result"
            )
          end}},
        {"maneuver_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_provider_result_value(
              row,
              "maneuver_result"
            )
          end}},
        {"requirement_type", {:from, :requirement, "requirement_type"}},
        {"required_authority",
         {:env_fun,
          fn row, env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_value(
              row,
              "required_authority"
            ) || env.bound.requirement["required_authority"] ||
              env.bound.rule_match["required_authority"] ||
              env.bound.policy_escalation["required_authority"]
          end}},
        {"policy_bundle_id",
         {:first,
          [
            {:from, :requirement, "policy_bundle_id"},
            {:from, :policy_decision, "policy_bundle_id"}
          ]}},
        {"rule_id",
         {:first,
          [
            {:from, :requirement, "rule_id"},
            {:from, :rule_match, "rule_id"},
            {:from, :policy_escalation, "rule_id"}
          ]}},
        {"escalation_level",
         {:first,
          [
            {:from, :rule_match, "escalation_level"},
            {:from, :policy_escalation, "escalation_level"}
          ]}},
        {"escalation_queue",
         {:first,
          [
            {:from, :rule_match, "escalation_queue"},
            {:from, :policy_escalation, "escalation_queue"}
          ]}},
        {"escalation_role",
         {:first,
          [
            {:from, :rule_match, "escalation_role"},
            {:from, :policy_escalation, "escalation_role"}
          ]}},
        {"sla_s",
         {:first, [{:from, :rule_match, "sla_s"}, {:from, :policy_escalation, "sla_s"}]}},
        {"source_policy_decision", "policy_decision"},
        {"source_policy_escalation",
         {:env_fun, fn _row, env -> non_empty_map(env.bound.policy_escalation) end}},
        {"dependency_activity_ids", {:default, "dependency_activity_ids", []}},
        {"dependency_timeline_ids", {:default, "dependency_timeline_ids", []}},
        {"exclusive_with_activity_ids", {:default, "exclusive_with_activity_ids", []}},
        {"exclusive_with_timeline_ids", {:default, "exclusive_with_timeline_ids", []}},
        {"source_activity_context",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.OperationalTimeline.OperatorPackage.normalize_provider_result_artifact_fields(
              row["activity_context"]
            )
          end}},
        {"source_operational_timeline", :row}
      ],
      passthrough: ~w(
        activity_id timeline_id scenario_id activity_type operational_kind direction
        spacecraft_id ground_station_id target_id resource_id collection_id product_id
        product_ids payload_id instrument_id starts_at_s ends_at_s status locked
        required_operator_action operator_action_reason precondition_status
        blocked_precondition_count review_precondition_count blocked_precondition_types
        review_precondition_types preconditions execution_boundary scheduler_handoff_status
        scheduler_handoff_type scheduler_handoff_id scheduler_handoff_contract
        invalid_scheduler_handoff invalid_scheduler_handoff_reason source_scheduler_handoff
        source_scheduler_handoff_status replacement_scheduler_handoff_status
        execution_uncertainty_status execution_uncertainty timing_3sigma_s
        delta_v_3sigma_km_s delta_v_3sigma_magnitude_km_s execution_uncertainty_source
        planned_eclipse_overlap_fraction realized_eclipse_overlap_fraction
        planned_eclipse_overlap_s realized_eclipse_overlap_s planned_lighting_condition
        realized_lighting_condition lighting_condition_match_status
        planned_estimated_throughput_mb actual_throughput_mb throughput_delta_mb
        throughput_completion_fraction data_volume_mb planned_data_volume_mb
        actual_data_volume_mb data_volume_delta_mb data_volume_completion_fraction
        estimated_data_volume_mb estimated_storage_mb estimated_downlink_mb
        required_downlink_mb collection_ends_at_s planned_delivery_at_s
        actual_delivery_at_s max_latency_s planned_latency_s actual_latency_s
        latency_delta_s latency_margin_s source_window_id source_window_type
        schedule_conflict_status exclusivity_group timeline_integrity_status
        timeline_integrity_issue_count timeline_integrity_issue_types
        timeline_integrity_issues missing_dependency_activity_ids
        missing_dependency_timeline_ids self_dependency_activity_ids
        self_dependency_timeline_ids dependency_cycle_activity_ids
        dependency_cycle_timeline_ids dependency_order_violation_activity_ids
        dependency_order_violation_timeline_ids exclusivity_violation_activity_ids
        exclusivity_violation_timeline_ids exclusivity_violation_group
        timeline_identity_collision duplicate_timeline_identity_activity_count
        duplicate_timeline_identity_activity_ids duplicate_timeline_identity_activities
        superseded_required_operator_action superseded_operator_action_reason
        approval_requirements approval_rule_matches invalid_activity_input
        invalid_activity_input_reason source_activity has_source_window
        has_scheduler_handoff timeline_identity
      ),
      via: [
        {&Orbital.Review.Families.OperationalTimeline.OperatorPackage.row_or_context_value/2, ~w(
           pointing_mode pointing_target_id boresight_axis off_nadir_angle_deg
           slew_angle_deg slew_rate_deg_s pointing_error_deg pointing_status
           pointing_model pointing_source pointing_confidence attitude_mode
           attitude_target_id roll_deg pitch_deg yaw_deg attitude_error_deg
           attitude_status attitude_model attitude_source attitude_confidence
           setup_duration_s cooldown_duration_s telemetry_confirmation_required
           telemetry_confirmation_status link_protocol frequency_band modulation
           coding_scheme polarization data_rate_mbps downlink_rate_mbps data_rate_mb_s
           downlink_rate_mb_s actual_data_rate_mbps actual_downlink_rate_mbps
           actual_data_rate_mb_s actual_downlink_rate_mb_s delivered_rate_mbps
           received_rate_mbps delivered_rate_mb_s received_rate_mb_s actual_duration_s
           actual_contact_duration_s contact_duration_s link_margin_db snr_db eb_no_db
           bit_error_rate packet_loss_rate frame_loss_rate carrier_lock symbol_lock
           link_quality_status eclipse_overlap_fraction eclipse_overlap_s
           lighting_condition lighting_condition_detail lighting_condition_model
           lighting_detail_model lighting_confidence
           actual_data_rate_throughput_derivation resource_source_quality
           resource_trust_boundary resource_trust_boundary_status resource_provenance
           resource_blocking_dimension fuel_margin thermal_zone_id temperature_c
           planned_temperature_c actual_temperature_c temperature_delta_c
           min_operating_temperature_c max_operating_temperature_c thermal_margin_c
           thermal_status thermal_model thermal_source thermal_confidence power_margin
           storage_margin downlink_margin battery_capacity_wh battery_energy_used_wh
           battery_energy_generated_wh battery_state_of_charge spacecraft_available
           payload_available antenna_available degraded mode incompatible_activity_types
           suppressed_activity_types score score_terms target_priority
           target_priority_source target_priority_objective_ids
           target_priority_objective_type image_quality_score image_quality_status
           image_quality_source cloud_cover_fraction blur_score contact_success
           contact_success_factor contact_success_factor_source command_success
           command_authority_status command_safety_status command_authorized
           command_safety_checked command_success_factor command_success_factor_source
           observation_success observation_success_factor
           observation_success_factor_source feedback_weight feedback_weight_source
           maneuver_success maneuver_success_factor maneuver_success_factor_source
           station_availability station_contention_status station_calendar_entry_id
           station_calendar_status station_calendar_overlap_count
           station_calendar_overlap_entry_ids station_calendar_overlap_availabilities
           station_calendar_entry_ambiguous station_calendar_ambiguous_entry_count
           station_calendar_ambiguous_entry_ids
           station_calendar_reservation_overlap_count station_calendar_reservation_ids
           station_calendar_reserved_by station_calendar_reservation_statuses
           station_calendar_reservation_expires_at_s
           station_calendar_trust_boundary_status trust_boundary provenance
           station_reservation_id station_reservation_expires_at_s station_reserved_by
           station_reservation_status station_reservation_match_status
           source_station_calendar_entry source_station_calendar_overlaps
         )}
      ]
    }
  end
end
