defmodule OrbitalDynamics.ResourceFilter.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "resource_filter_report.v1",
    family: "resource_filter_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "resource_summary_availability_and_margin_filter"
  field :input_candidate_count, :integer, required: true, min: 0
  field :kept_candidate_count, :integer, required: true, min: 0
  field :suppressed_candidate_count, :integer, required: true, min: 0

  field :suppressed_candidates,
        list_of(nested(OrbitalDynamics.ResourceFilter.ReportSpec.SuppressedCandidates)),
        required: true

  field :policy, :map

  field :model_limits,
        list_of(
          enum([
            "artifact_level_only",
            "externally_supplied_resource_summary",
            "no_subsystem_simulation",
            "no_resource_time_propagation",
            "no_schedule_mutation"
          ])
        ),
        const: [
          "artifact_level_only",
          "externally_supplied_resource_summary",
          "no_subsystem_simulation",
          "no_resource_time_propagation",
          "no_schedule_mutation"
        ]

  field :assumptions, :object do
    field :execution_boundary, :string,
      required: true,
      const: "artifact_only_no_schedule_mutation"

    field :operator_authority, :string, required: true, const: "not_granted_by_resource_filter"
    field :resource_state_propagation, :string, required: true, const: "not_performed"

    field :candidate_stable_identity_fields,
          list_of(
            enum([
              "scenario_id",
              "spacecraft_id",
              "ground_station_id",
              "target_id",
              "source_window_id",
              "station_calendar_entry_id",
              "station_reservation_id"
            ])
          ),
          const: [
            "scenario_id",
            "spacecraft_id",
            "ground_station_id",
            "target_id",
            "source_window_id",
            "station_calendar_entry_id",
            "station_reservation_id"
          ]

    field :provider_direction_aliases, map_of(:string),
      const: %{
        "cmd" => "command",
        "commanding" => "command",
        "commands" => "command",
        "dl" => "downlink",
        "down" => "downlink",
        "down_link" => "downlink",
        "downlinking" => "downlink",
        "health" => "health_check",
        "health_check_window" => "health_check",
        "healthcheck" => "health_check",
        "s_band_command" => "command",
        "sband_command" => "command",
        "track" => "tracking",
        "track_ing" => "tracking",
        "tracking_pass" => "tracking",
        "up" => "uplink",
        "up_link" => "uplink"
      }

    field :provider_result_map_value_keys,
          list_of(
            enum([
              "result",
              "results",
              "outcome",
              "outcomes",
              "status",
              "state",
              "disposition",
              "provider_result",
              "provider_results",
              "provider_outcome",
              "provider_outcomes",
              "provider_status",
              "provider_state",
              "provider_code",
              "code",
              "reason",
              "reasons",
              "message",
              "messages",
              "error",
              "errors",
              "details",
              "metadata",
              "provider",
              "diagnostics"
            ])
          ),
          const: [
            "result",
            "results",
            "outcome",
            "outcomes",
            "status",
            "state",
            "disposition",
            "provider_result",
            "provider_results",
            "provider_outcome",
            "provider_outcomes",
            "provider_status",
            "provider_state",
            "provider_code",
            "code",
            "reason",
            "reasons",
            "message",
            "messages",
            "error",
            "errors",
            "details",
            "metadata",
            "provider",
            "diagnostics"
          ]

    field :resource_availability_aliases, map_of(list_of(:string)),
      const: %{
        "antenna_available" => ["antenna_available?", "antenna_status"],
        "payload_available" => ["payload_available?", "payload_status"],
        "spacecraft_available" => [
          "spacecraft_available?",
          "spacecraft_availability",
          "spacecraft_status"
        ]
      }

    field :resource_availability_false_tokens,
          list_of(
            enum([
              "false",
              "no",
              "n",
              "unavailable",
              "offline",
              "down",
              "outage",
              "maintenance",
              "disabled",
              "0"
            ])
          ),
          const: [
            "false",
            "no",
            "n",
            "unavailable",
            "offline",
            "down",
            "outage",
            "maintenance",
            "disabled",
            "0"
          ]

    field :resource_availability_true_tokens,
          list_of(
            enum(["true", "yes", "y", "available", "nominal", "operational", "enabled", "1"])
          ),
          const: ["true", "yes", "y", "available", "nominal", "operational", "enabled", "1"]

    field :resource_degraded_aliases, list_of(enum(["degraded?"])), const: ["degraded?"]

    field :resource_filter_policy_fields,
          list_of(
            enum([
              "min_activity_fuel_margin",
              "min_activity_thermal_margin_c",
              "min_observe_power_margin",
              "min_observe_storage_margin",
              "min_downlink_power_margin",
              "min_downlink_margin"
            ])
          ),
          const: [
            "min_activity_fuel_margin",
            "min_activity_thermal_margin_c",
            "min_observe_power_margin",
            "min_observe_storage_margin",
            "min_downlink_power_margin",
            "min_downlink_margin"
          ]

    field :resource_margin_aliases, map_of(list_of(:string)),
      const: %{
        "battery_state_of_charge" => ["battery_soc"],
        "downlink_margin" => ["downlink_capacity_margin"],
        "storage_margin" => ["storage_capacity_margin"]
      }

    field :resource_power_margin_source_aliases,
          list_of(enum(["battery_state_of_charge", "battery_soc"])),
          const: ["battery_state_of_charge", "battery_soc"]

    field :row_review_statuses, list_of(enum(["operator_review_required"])),
      const: ["operator_review_required"]

    field :station_calendar_direction_aliases, map_of(:string),
      const: %{
        "cmd" => "command",
        "commanding" => "command",
        "commands" => "command",
        "dl" => "downlink",
        "down" => "downlink",
        "down_link" => "downlink",
        "downlinking" => "downlink",
        "health" => "health_check",
        "health_check_window" => "health_check",
        "healthcheck" => "health_check",
        "s_band_command" => "command",
        "sband_command" => "command",
        "track" => "tracking",
        "track_ing" => "tracking",
        "tracking_pass" => "tracking",
        "up" => "command",
        "up_link" => "command",
        "uplink" => "command",
        "x_band_downlink" => "downlink"
      }

    field :station_calendar_id_list_fields,
          list_of(
            enum([
              "station_calendar_overlap_entry_ids",
              "station_calendar_ambiguous_entry_ids",
              "station_calendar_reservation_ids"
            ])
          ),
          const: [
            "station_calendar_overlap_entry_ids",
            "station_calendar_ambiguous_entry_ids",
            "station_calendar_reservation_ids"
          ]

    field :suppression_reasons,
          list_of(
            enum([
              "fuel_margin_below_policy",
              "thermal_margin_below_policy",
              "spacecraft_unavailable",
              "payload_unavailable",
              "spacecraft_degraded_payload_unavailable",
              "activity_type_suppressed_by_resource_summary",
              "activity_type_incompatible_with_resource_summary",
              "ambiguous_resource_summary",
              "power_margin_below_observe_policy",
              "storage_margin_below_observe_policy",
              "antenna_unavailable",
              "power_margin_below_downlink_policy",
              "downlink_margin_below_policy",
              "invalid_candidate_input",
              "invalid_resource_summary_input"
            ])
          ),
          const: [
            "fuel_margin_below_policy",
            "thermal_margin_below_policy",
            "spacecraft_unavailable",
            "payload_unavailable",
            "spacecraft_degraded_payload_unavailable",
            "activity_type_suppressed_by_resource_summary",
            "activity_type_incompatible_with_resource_summary",
            "ambiguous_resource_summary",
            "power_margin_below_observe_policy",
            "storage_margin_below_observe_policy",
            "antenna_unavailable",
            "power_margin_below_downlink_policy",
            "downlink_margin_below_policy",
            "invalid_candidate_input",
            "invalid_resource_summary_input"
          ]
  end

  field :input_resource_summary_count, :integer, min: 0
  field :valid_resource_summary_count, :integer, min: 0
  field :invalid_resource_summary_input_count, :integer, min: 0
  field :invalid_resource_summary_input_ids, list_of(:stable_id)
  field :invalid_resource_summary_inputs, list_of(:map)
  field :resource_source_quality_counts, map_of(integer(min: 0))
  field :resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :suppressed_resource_source_quality_counts, map_of(integer(min: 0))
  field :suppressed_candidate_ids_by_resource_source_quality, map_of(list_of(:stable_id))
  field :suppressed_resource_trust_boundary_status_counts, map_of(integer(min: 0))
  field :suppressed_candidate_ids_by_resource_trust_boundary_status, map_of(list_of(:stable_id))
  field :invalid_candidate_input_count, :integer, min: 0
  field :invalid_candidate_input_ids, list_of(:stable_id)
  field :duplicate_suppressed_candidate_row_count, :integer, min: 0
  field :duplicate_suppressed_candidate_id_count, :integer, min: 0

  # Bridge (SPEC_GUIDE "Bridging"): the cross-field checks still live in the hand-written
  # validator. Primitive field checks are derived above and run first, so this only runs on
  # artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.ResourceValidation.validate_resource_filter_report(
        [],
        path,
        artifact
      )
end
