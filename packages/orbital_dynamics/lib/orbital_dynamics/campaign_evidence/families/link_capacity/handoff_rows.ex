defmodule OrbitalDynamics.CampaignEvidence.Families.LinkCapacity.HandoffRows do
  @moduledoc """
  The scheduler handoff manifest row of a link capacity review row.
  """

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    %{
      computed: [
        {"id", {:text, ["scheduler_handoff:link_capacity:", {:first, ["id", {:env, :rank}]}]}},
        {"rank", {:env, :rank}},
        {"import_action", {:const, "review_link_capacity"}},
        {"import_status",
         {:call, :adapter_import_status,
          [{:const, "present"}, {:default, "approval_status", "operator_review_required"}]}},
        {"import_side", {:const, "source"}},
        {"source_review_action", {:call, :source_review_action, [:row]}},
        {"approval_status", {:default, "approval_status", "operator_review_required"}},
        {"contact_result", {:call, :provider_result_artifact_value, ["contact_result"]}},
        {"command_result", {:call, :provider_result_artifact_value, ["command_result"]}},
        {"scheduler_handoff_status", {:const, "present"}},
        {"has_scheduler_handoff", {:const, false}},
        {"source_review_row", :row},
        {"source_review_row_id", "id"},
        {"source_review_type", "review_type"}
      ],
      passthrough: ~w(
        source subject_id branch_id contact_id input_role ground_station_id
        required_operator_action reason contact_count ignored_contact_count
        ignored_contact_ids ignored_contact_reason_counts selected_contact_count
        ignored_selected_contact_count ignored_selected_contact_ids
        ignored_selected_contact_reason_counts estimated_throughput_mb
        selected_estimated_throughput_mb capacity_adjusted_throughput_mb
        selected_capacity_adjusted_throughput_mb
        unused_capacity_adjusted_throughput_mb selected_capacity_utilization_fraction
        selection_utilization_status required_downlink_mb
        required_downlink_contact_count required_downlink_contact_ids
        downlink_completion_source downlink_completion_sources
        selected_downlink_shortfall_mb downlink_requirement_status
        actual_throughput_mb actual_throughput_contact_count
        actual_throughput_contact_ids actual_data_rate_throughput_derivations
        actual_completion_fraction actual_completion_contact_count
        actual_completion_contact_ids actual_downlink_completion_ratio
        unmatched_actual_throughput_contact_count
        unmatched_actual_throughput_contact_ids
        unmatched_actual_completion_contact_count
        unmatched_actual_completion_contact_ids
        ambiguous_actual_throughput_contact_count
        ambiguous_actual_throughput_contact_ids
        ambiguous_actual_completion_contact_count
        ambiguous_actual_completion_contact_ids actual_downlink_shortfall_mb
        actual_downlink_requirement_status contact_success contact_success_factor
        contact_success_factor_source command_success command_success_factor
        command_success_factor_source station_calendar_entry_ids
        station_calendar_provider_ids station_calendar_provider_entry_ids
        station_calendar_directions station_reservation_ids
        station_reservation_expires_at_s station_reserved_bys
        station_reservation_statuses station_reservation_match_statuses
        capacity_fraction_min capacity_fraction_max contact_ids selected_contact_ids
        duplicate_contact_ids duplicate_contact_candidate_count
        ambiguous_selected_contact_ids ambiguous_selected_contact_id_count
        unmatched_selected_contact_ids unmatched_selected_contact_count
        invalid_contact_input invalid_contact_input_reason
        invalid_policy_required_downlink_station_count
        invalid_policy_required_downlink_station_ids requirement_type
        required_authority policy_bundle_id rule_id escalation_level escalation_queue
        escalation_role sla_s approval_requirements approval_rule_matches
        source_contact_candidate source_link_capacity source_policy_decision
        source_policy_escalation
      )
    }
  end
end
