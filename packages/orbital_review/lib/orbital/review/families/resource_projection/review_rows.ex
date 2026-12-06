defmodule Orbital.Review.Families.ResourceProjection.ReviewRows do
  @moduledoc """
  The operator review row of the resource projection family (see `Orbital.Lineage.Rows`). The caller binds the
  values its preamble computed: spacecraft_id, flow_rows, first_pressure, requirement, rule_match, policy_decision, policy_escalation.
  """

  import Orbital.Review.Families.Support.RowSupport, only: [non_empty_map: 1, review_id: 1]

  @doc "The row spec."
  def spec do
    %{
      computed: [
        {"id",
         {:env_fun,
          fn _row, env ->
            review_id(["resource_projection", env.bound.spacecraft_id, env.index])
          end}},
        {"review_type", {:const, "resource_projection_review"}},
        {"source", {:env, :source}},
        {"subject_id", {:bound, :spacecraft_id}},
        {"spacecraft_id", {:bound, :spacecraft_id}},
        {"action", {:const, "review_resource_projection"}},
        {"required_operator_action", {:const, "review_resource_projection"}},
        {"approval_status", {:first, ["approval_status", {:const, "operator_review_required"}]}},
        {"reason",
         {:env_fun,
          fn row, _env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.resource_projection_reason(
              row
            )
          end}},
        {"resource_flow_count", {:env_fun, fn _row, env -> length(env.bound.flow_rows) end}},
        {"total_battery_energy_consumed_wh",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.sum_resource_flow_number(
              env.bound.flow_rows,
              "battery_energy_consumed_wh"
            )
          end}},
        {"total_battery_energy_generated_wh",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.sum_resource_flow_number(
              env.bound.flow_rows,
              "battery_energy_generated_wh"
            )
          end}},
        {"net_battery_energy_delta_wh",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.sum_resource_flow_number(
              env.bound.flow_rows,
              "battery_energy_delta_wh"
            )
          end}},
        {"peak_storage_overflow_mb",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.peak_resource_flow_number(
              env.bound.flow_rows,
              "storage_overflow_mb"
            )
          end}},
        {"peak_downlink_shortfall_mb",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.peak_resource_flow_number(
              env.bound.flow_rows,
              "downlink_shortfall_mb"
            )
          end}},
        {"peak_battery_overuse_wh",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.peak_resource_flow_number(
              env.bound.flow_rows,
              "battery_overuse_wh"
            )
          end}},
        {"peak_unused_downlink_capacity_mb",
         {:env_fun,
          fn _row, env ->
            Orbital.Review.Families.ResourceProjection.OperatorPackage.peak_resource_flow_number(
              env.bound.flow_rows,
              "unused_downlink_capacity_mb"
            )
          end}},
        {"first_resource_pressure_activity_id", {:from, :first_pressure, "activity_id"}},
        {"first_resource_pressure_activity_type", {:from, :first_pressure, "activity_type"}},
        {"first_resource_pressure_kind", {:from, :first_pressure, "kind"}},
        {"first_resource_pressure_starts_at_s", {:from, :first_pressure, "starts_at_s"}},
        {"first_resource_pressure_direction", {:from, :first_pressure, "direction"}},
        {"first_resource_pressure_ground_station_id",
         {:from, :first_pressure, "ground_station_id"}},
        {"first_resource_pressure_station_calendar_entry_id",
         {:from, :first_pressure, "station_calendar_entry_id"}},
        {"first_resource_pressure_station_calendar_provider_id",
         {:from, :first_pressure, "station_calendar_provider_id"}},
        {"first_resource_pressure_station_calendar_provider_entry_id",
         {:from, :first_pressure, "station_calendar_provider_entry_id"}},
        {"first_resource_pressure_station_calendar_directions",
         {:from, :first_pressure, "station_calendar_directions"}},
        {"first_resource_pressure_capacity_fraction",
         {:from, :first_pressure, "capacity_fraction"}},
        {"first_resource_pressure_source_window_id",
         {:from, :first_pressure, "source_window_id"}},
        {"first_resource_pressure_source_window_type",
         {:from, :first_pressure, "source_window_type"}},
        {"first_resource_pressure_source_window", {:from, :first_pressure, "source_window"}},
        {"source_window_id", {:from, :first_pressure, "source_window_id"}},
        {"source_window_type", {:from, :first_pressure, "source_window_type"}},
        {"source_window", {:from, :first_pressure, "source_window"}},
        {"warnings", {:default, "warnings", []}},
        {"requirement_type", {:from, :requirement, "requirement_type"}},
        {"required_authority",
         {:first,
          [
            {:from, :requirement, "required_authority"},
            {:from, :rule_match, "required_authority"},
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
        {"source_resource_projection", :row}
      ],
      passthrough: ~w(
        activity_count effective_activity_count ignored_activity_count
        ignored_activity_ids observation_count downlink_count
        estimated_storage_produced_mb estimated_downlink_mb
        storage_limited_downlinked_mb unused_downlink_capacity_mb
        starting_storage_used_mb projected_storage_used_mb storage_capacity_mb
        starting_storage_margin projected_storage_margin projected_storage_remaining_mb
        projected_storage_overflow_mb downlink_capacity_mb starting_downlink_margin
        projected_downlink_margin projected_downlink_remaining_mb
        projected_downlink_shortfall_mb projected_power_margin
        projected_battery_energy_used_wh projected_battery_state_of_charge
        projected_battery_overuse_wh resource_pressure_status resource_pressure_types
        resource_source_quality resource_trust_boundary resource_trust_boundary_status
        resource_provenance fuel_margin power_margin thermal_margin_c
        spacecraft_available payload_available antenna_available mode
        incompatible_activity_types suppressed_activity_types approval_requirements
        approval_rule_matches source_resource_projection_flow_summary
      )
    }
  end
end
