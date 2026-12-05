defmodule OrbitalDynamics.Communications.LinkCapacity.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "link_capacity_report.v1",
    family: "link_capacity_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "fixed_rate_downlink_capacity_summary"
  field :source, :string, required: true
  field :contact_count, :integer, required: true, min: 0
  field :selected_contact_count, :integer, required: true, min: 0
  field :estimated_throughput_mb, :number, required: true
  field :selected_estimated_throughput_mb, :number, required: true

  field :rows, list_of(nested(OrbitalDynamics.Communications.LinkCapacity.ReportSpec.Rows)),
    required: true

  field :assumptions, :object, required: true, schema: %{"required" => []} do
    field :downlink_rate_mb_s, :number

    field :execution_boundary, :string,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"

    field :operator_authority, :string, const: "not_granted_by_summary"

    field :provider_direction_aliases,
          map_of(enum(["command", "uplink", "downlink", "tracking", "health_check"])),
          const:
            {:source,
             {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
              :provider_direction_aliases}},
          const_message: "must match LinkCapacity provider direction aliases"

    field :source, :string, const: "link_capacity_report.v1"

    field :source_station_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.LinkCapacity.ReportSpec.SourceStationCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
              :source_station_capacity_value_paths}},
          const_message: "must match LinkCapacity source station capacity value paths"

    field :station_availability_precedence, map_of(integer(min: 0)),
      const:
        {:source,
         {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
          :station_availability_precedence}},
      const_message: "must match LinkCapacity station availability precedence"

    field :station_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.LinkCapacity.ReportSpec.SourceStationCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
              :source_station_capacity_value_paths}},
          const_message: "must match LinkCapacity station capacity value paths"

    field :station_unavailable_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
               :station_unavailable_aliases}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.LinkCapacity, :capabilities, [],
              :station_unavailable_aliases}},
          const_message: "must match LinkCapacity station unavailable aliases"
  end

  field :model_limits,
        list_of(
          enum({OrbitalDynamics.Communications.LinkCapacity, :capabilities, [], :known_limits})
        ),
        schema: %{
          "oneOf" => [
            %{
              "const" => [
                "artifact_level_only",
                "fixed_rate_summary",
                "no_link_budget_model",
                "limited_realized_selected_throughput_reconciliation",
                "limited_realized_selected_completion_fraction_reconciliation",
                "no_full_realized_contact_reconciliation",
                "no_modulation_or_coding_model",
                "no_provider_reservation",
                "no_schedule_mutation"
              ]
            },
            %{
              "const" => [
                "artifact_level_only",
                "fixed_rate_summary",
                "limited_realized_selected_throughput_reconciliation",
                "limited_realized_selected_completion_fraction_reconciliation",
                "no_full_realized_contact_reconciliation",
                "no_provider_reservation",
                "no_schedule_mutation"
              ]
            }
          ]
        }

  field :capacity_adjusted_throughput_mb, :number
  field :selected_capacity_adjusted_throughput_mb, :number
  field :unused_capacity_adjusted_throughput_mb, :number
  field :selected_capacity_utilization_fraction, :number, min: 0.0, max: 1.0
  field :selection_utilization_status, :string
  field :effective_contact_count, :integer, min: 0
  field :ignored_contact_count, :integer, min: 0
  field :ignored_contact_ids, list_of(:stable_id)
  field :ignored_contact_reason_counts, map_of(integer(min: 0))
  field :ignored_selected_contact_count, :integer, min: 0
  field :ignored_selected_contact_ids, list_of(:stable_id)
  field :ignored_selected_contact_reason_counts, map_of(integer(min: 0))
  field :ambiguous_selected_contact_id_count, :integer, min: 0
  field :ambiguous_selected_contact_ids, list_of(:stable_id)
  field :duplicate_contact_candidate_count, :integer, min: 0
  field :duplicate_contact_id_count, :integer, min: 0
  field :unmatched_selected_contact_count, :integer, min: 0
  field :unmatched_selected_contact_ids, list_of(:stable_id)
  field :required_downlink_mb, :number
  field :required_downlink_contact_count, :integer, min: 0
  field :required_downlink_contact_ids, list_of(:string)
  field :selected_downlink_shortfall_mb, :number
  field :downlink_requirement_status, :string
  field :actual_throughput_mb, :number
  field :actual_throughput_contact_count, :integer, min: 0
  field :actual_throughput_contact_ids, list_of(:stable_id)
  field :actual_completion_contact_count, :integer, min: 0
  field :actual_completion_contact_ids, list_of(:stable_id)
  field :unmatched_actual_throughput_contact_count, :integer, min: 0
  field :unmatched_actual_throughput_contact_ids, list_of(:stable_id)
  field :ambiguous_actual_throughput_contact_count, :integer, min: 0
  field :ambiguous_actual_throughput_contact_ids, list_of(:stable_id)
  field :unmatched_actual_completion_contact_count, :integer, min: 0
  field :unmatched_actual_completion_contact_ids, list_of(:stable_id)
  field :ambiguous_actual_completion_contact_count, :integer, min: 0
  field :ambiguous_actual_completion_contact_ids, list_of(:stable_id)
  field :actual_downlink_completion_ratio, :number, min: 0, max: 1

  field :actual_data_rate_throughput_derivations, list_of(:object) do
    field :actual_data_rate_mb_s, :number
    field :actual_data_rate_mbps, :number
    field :actual_throughput_mb, :number
    field :derivation, :string
    field :duration_s, :number
    field :rate_unit, :string
  end

  field :downlink_completion_sources, list_of(:string)
  field :invalid_contact_input_count, :integer, min: 0
  field :invalid_contact_input_ids, list_of(:stable_id)

  field :invalid_contact_inputs, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :invalid_selected_contact_input_count, :integer, min: 0
  field :invalid_selected_contact_input_ids, list_of(:stable_id)

  field :invalid_selected_contact_inputs, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  field :station_reservation_ids, list_of(:stable_id)
  field :station_reservation_expires_at_s, list_of(:number)
  field :station_reserved_bys, list_of(:string)
  field :station_reservation_statuses, list_of(:string)
  field :invalid_policy_required_downlink_station_count, :integer, min: 0
  field :invalid_policy_required_downlink_station_ids, list_of(:string)
  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :downlink_link_budget_count, :integer, min: 0
  field :downlink_link_budget_ids, list_of(:stable_id)

  field :downlink_link_budgets,
        list_of(
          nested(OrbitalDynamics.Communications.LinkCapacity.ReportSpec.DownlinkLinkBudgets)
        )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Communications.LinkCapacity.Checks.report_semantics([], path, artifact)
end
