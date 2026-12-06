defmodule OrbitalDynamics.CampaignEvidence.Families.ContactAllocation.HandoffRows do
  @moduledoc """
  The scheduler handoff manifest row of a contact allocation review row.
  """

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed: [
        {"id",
         {:text, ["scheduler_handoff:contact_allocation:", {:first, ["id", {:env, :rank}]}]}},
        {"rank", {:env, :rank}},
        {"import_action", {:fun, &__MODULE__.import_action/1}},
        {"import_status",
         {:call, :adapter_import_status,
          [
            {:default, "scheduler_handoff_status", "present"},
            {:default, "approval_status", "operator_review_required"}
          ]}},
        {"import_side", {:const, "source"}},
        {"source_review_action", {:call, :source_review_action, [:row]}},
        {"approval_status", {:default, "approval_status", "operator_review_required"}},
        {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
        {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
        {"scheduler_handoff_status", {:default, "scheduler_handoff_status", "present"}},
        {"has_scheduler_handoff", {:const, false}},
        {"source_review_row", :row},
        {"source_review_row_id", "id"},
        {"source_review_type", "review_type"}
      ],
      passthrough: ~w(
        subject_id branch_id activity_id activity_type contact_id scenario_id
        spacecraft_id ground_station_id direction starts_at_s ends_at_s
        source_window_id source_window_type source_window actual_throughput_mb
        actual_data_rate_throughput_derivation completed_fraction required_downlink_mb
        candidate_downlink_mb downlink_completion_ratio selected_downlink_shortfall_mb
        downlink_requirement_status downlink_completion_source
        downlink_completion_sources required_capacity_fraction
        required_capacity_fraction_source contact_success contact_success_factor
        contact_success_factor_source command_success command_success_factor
        command_success_factor_source allocation_status effective_allocation_status
        allocation_reason selected contention_group_id selected_contact_id
        deferred_contact_ids capacity_pack_group_id capacity_pack_status
        capacity_pack_capacity_fraction capacity_pack_used_fraction selected_priority
        selected_priority_source deferred_contact_priorities requested_priority_fields
        priority_field_evidence_counts priority_fields_without_numeric_evidence_count
        priority_fields_without_numeric_evidence resolution_priority_override_count
        resolution_priority_override_contact_ids ignored_priority_override_count
        ignored_priority_override_keys ignored_priority_override_contact_ids
        ignored_priority_override_input suppressed_reason
        duplicate_contact_id_collision duplicate_contact_index
        duplicate_contact_candidate_count duplicate_contact_candidate_ids
        duplicate_contact_candidates station_calendar_entry_id
        station_calendar_provider_id station_calendar_provider_entry_id
        station_calendar_directions station_calendar_status
        station_calendar_overlap_count station_calendar_overlap_entry_ids
        station_calendar_overlap_availabilities station_calendar_entry_ambiguous
        station_calendar_ambiguous_entry_count station_calendar_ambiguous_entry_ids
        station_calendar_reservation_overlap_count station_calendar_reservation_ids
        station_calendar_reserved_by station_calendar_reservation_statuses
        station_calendar_reservation_expires_at_s provider_counteroffer_id
        provider_counteroffer_status provider_counteroffer_negotiation_state
        provider_counteroffer_reason_code provider_counteroffer_cost_delta
        provider_counteroffer_lock_deadline_s provider_counteroffer_starts_at_s
        provider_counteroffer_ends_at_s provider_counteroffer_start_delta_s
        provider_counteroffer_end_delta_s provider_counteroffer_duration_delta_s
        station_calendar_trust_boundary_status trust_boundary provenance
        station_availability capacity_fraction station_contention_status
        station_reservation_id station_reservation_expires_at_s station_reserved_by
        station_reservation_status station_reservation_match_status
        provider_reservation_request_status provider_reservation_request_summary_model
        provider_reservation_request_summary_schema_contract
        provider_reservation_request_source_artifact_type
        provider_reservation_request_source
        provider_reservation_request_execution_boundary provider_reservation_execution
        resource_blocking_dimension resource_source_quality resource_trust_boundary
        resource_trust_boundary_status resource_provenance fuel_margin
        thermal_margin_c power_margin storage_margin downlink_margin
        battery_capacity_wh battery_energy_used_wh battery_energy_generated_wh
        battery_state_of_charge spacecraft_available planned_spacecraft_available
        realized_spacecraft_available spacecraft_available_match_status
        payload_available planned_payload_available realized_payload_available
        payload_available_match_status antenna_available planned_antenna_available
        realized_antenna_available antenna_available_match_status degraded
        planned_degraded realized_degraded degraded_match_status mode planned_mode
        realized_mode mode_match_status incompatible_activity_types
        suppressed_activity_types base_station_calendar_row_id
        duplicate_station_calendar_row_id_collision
        duplicate_station_calendar_row_index duplicate_station_calendar_row_count
        policy_classification required_operator_action reason requirement_type
        required_authority policy_bundle_id rule_id escalation_level escalation_queue
        escalation_role sla_s approval_requirements approval_rule_matches
        source_contact_allocation source_contact_candidate source_resource_summary
        source_resource_suppression source_contact_suppression
        source_station_calendar_entry source_station_calendar_overlaps
        source_contention_recommendation source_provider_reservation_request_summary
        source_policy_decision source_policy_escalation
      )
    }
  end

  @doc false
  def import_action(%{"provider_reservation_request_status" => "request_ready"}),
    do: "review_provider_reservation_request"

  def import_action(_row), do: "review_contact_allocation"
end
