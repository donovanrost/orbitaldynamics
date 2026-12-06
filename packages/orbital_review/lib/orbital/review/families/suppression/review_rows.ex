defmodule Orbital.Review.Families.Suppression.ReviewRows do
  @moduledoc """
  The operator review row of the suppression family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: requirement, rule_match, policy_decision, policy_escalation.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [non_empty_map: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun, fn row, env -> review_id(["resource_suppression", row["id"], env.index]) end}},
        {"review_type", {:const, "resource_suppression"}},
        {"source", {:env, :source}},
        {"subject_id", "id"},
        {"activity_id", "id"},
        {"activity_type", "type"},
        {"action",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.Suppression.OperatorPackage.resource_suppression_action(row)
          end}},
        {"required_operator_action",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.Suppression.OperatorPackage.resource_suppression_action(row)
          end}},
        {"approval_status", {:first, ["approval_status", {:const, "operator_review_required"}]}},
        {"reason",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.Suppression.OperatorPackage.resource_suppression_reason(row)
          end}},
        {"contact_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.Suppression.OperatorPackage.provider_result_artifact_value(
              row["contact_result"]
            )
          end}},
        {"command_result",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.Suppression.OperatorPackage.provider_result_artifact_value(
              row["command_result"]
            )
          end}},
        {"requirement_type", {:from, :requirement, "requirement_type"}},
        {"required_authority",
         {:first,
          [
            {:from, :requirement, "required_authority"},
            {:from, :policy_escalation, "required_authority"}
          ]}},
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
        {"source_resource_suppression", :row}
      ],
      passthrough: ~w(
        base_candidate_id suppressed_reason scenario_id spacecraft_id target_id
        ground_station_id direction starts_at_s ends_at_s source_window_id
        contact_success contact_success_factor contact_success_factor_source
        command_success command_success_factor command_success_factor_source
        station_availability station_calendar_entry_id station_calendar_directions
        station_calendar_status station_calendar_overlap_count
        station_calendar_overlap_entry_ids station_calendar_overlap_availabilities
        station_calendar_entry_ambiguous station_calendar_ambiguous_entry_count
        station_calendar_ambiguous_entry_ids station_calendar_reservation_overlap_count
        station_calendar_reservation_ids station_calendar_reserved_by
        station_calendar_reservation_statuses station_calendar_reservation_expires_at_s
        source_station_calendar_entry source_station_calendar_overlaps
        station_contention_status station_reservation_id
        station_reservation_expires_at_s station_reserved_by station_reservation_status
        station_reservation_match_status resource_source_quality resource_trust_boundary
        resource_trust_boundary_status resource_provenance resource_blocking_dimension
        fuel_margin thermal_margin_c power_margin storage_margin downlink_margin
        battery_capacity_wh battery_energy_used_wh battery_energy_generated_wh
        battery_state_of_charge spacecraft_available payload_available antenna_available
        degraded mode incompatible_activity_types suppressed_activity_types
        duplicate_suppressed_candidate_id_collision duplicate_suppressed_candidate_index
        duplicate_suppressed_candidate_count invalid_candidate_input
        invalid_candidate_input_reason invalid_resource_summary_input
        invalid_resource_summary_input_reason source_candidate source_resource_summary
        approval_requirements approval_rule_matches
      )
    }
  end
end
