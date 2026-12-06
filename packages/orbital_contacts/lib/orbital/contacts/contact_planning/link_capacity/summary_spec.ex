defmodule Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "link_capacity_summary.v2",
    family: "link_capacity_summary",
    version: 2,
    nested_contracts: ["link_capacity_report.v2"]

  schema_contract_field(description: nil)
  field(:model, :string, required: true, const: "artifact_only_link_capacity_summary")
  field(:source_artifact_type, enum(["link_capacity_report.v2"]), required: true)
  field(:source, :string, required: true)
  field(:station_count, :integer, required: true, min: 0)
  field(:contact_count, :integer, required: true, min: 0)
  field(:effective_contact_count, :integer, required: true, min: 0)
  field(:ignored_contact_count, :integer, required: true, min: 0)
  field(:selected_contact_count, :integer, required: true, min: 0)
  field(:ignored_selected_contact_count, :integer, required: true, min: 0)
  field(:required_downlink_contact_count, :integer, required: true, min: 0)
  field(:actual_throughput_contact_count, :integer, required: true, min: 0)
  field(:actual_completion_contact_count, :integer, required: true, min: 0)
  field(:unmatched_actual_throughput_contact_count, :integer, required: true, min: 0)
  field(:ambiguous_actual_throughput_contact_count, :integer, required: true, min: 0)
  field(:unmatched_actual_completion_contact_count, :integer, required: true, min: 0)
  field(:ambiguous_actual_completion_contact_count, :integer, required: true, min: 0)
  field(:invalid_contact_input_count, :integer, required: true, min: 0)
  field(:invalid_selected_contact_input_count, :integer, required: true, min: 0)
  field(:invalid_policy_required_downlink_station_count, :integer, required: true, min: 0)
  field(:selected_downlink_shortfall_mb, :number, required: true)
  field(:actual_downlink_shortfall_mb, :number, required: true)
  field(:capacity_adjusted_throughput_mb, :number, required: true)
  field(:selected_capacity_adjusted_throughput_mb, :number, required: true)
  field(:unused_capacity_adjusted_throughput_mb, :number, required: true)
  field(:ignored_contact_reason_counts, map_of(integer(min: 0)), required: true)
  field(:ignored_selected_contact_reason_counts, map_of(integer(min: 0)), required: true)
  field(:station_reservation_match_status_counts, map_of(integer(min: 0)), required: true)
  field(:station_reservation_ids, list_of(:stable_id), required: true)
  field(:station_reservation_expires_at_s, list_of(:number), required: true)
  field(:station_reserved_bys, list_of(:string), required: true)
  field(:station_reservation_statuses, list_of(:string), required: true)
  field(:contact_ids, list_of(:stable_id), required: true)
  field(:selected_contact_ids, list_of(:stable_id), required: true)
  field(:ignored_contact_ids, list_of(:stable_id), required: true)
  field(:ignored_selected_contact_ids, list_of(:stable_id), required: true)
  field(:required_downlink_contact_ids, list_of(:stable_id), required: true)
  field(:actual_throughput_contact_ids, list_of(:stable_id), required: true)
  field(:actual_completion_contact_ids, list_of(:stable_id), required: true)
  field(:unmatched_actual_throughput_contact_ids, list_of(:stable_id), required: true)
  field(:ambiguous_actual_throughput_contact_ids, list_of(:stable_id), required: true)
  field(:unmatched_actual_completion_contact_ids, list_of(:stable_id), required: true)
  field(:ambiguous_actual_completion_contact_ids, list_of(:stable_id), required: true)
  field(:ambiguous_selected_contact_ids, list_of(:stable_id), required: true)
  field(:unmatched_selected_contact_ids, list_of(:stable_id), required: true)
  field(:invalid_contact_input_ids, list_of(:stable_id), required: true)
  field(:invalid_selected_contact_input_ids, list_of(:stable_id), required: true)
  field(:invalid_policy_required_downlink_station_ids, list_of(:string), required: true)
  field(:ground_station_ids, list_of(:stable_id), required: true)
  field(:shortfall_ground_station_ids, list_of(:stable_id), required: true)
  field(:actual_shortfall_ground_station_ids, list_of(:stable_id), required: true)
  field(:selected_downlink_shortfall_mb_by_ground_station_id, map_of(:number), required: true)
  field(:actual_downlink_shortfall_mb_by_ground_station_id, map_of(:number), required: true)
  field(:ground_station_ids_by_station_availability, map_of(list_of(:stable_id)), required: true)

  field(:ground_station_ids_by_reservation_match_status, map_of(list_of(:stable_id)),
    required: true
  )

  field(:ground_station_ids_by_reservation_status, map_of(list_of(:stable_id)), required: true)
  field(:ground_station_ids_by_reserved_by, map_of(list_of(:stable_id)), required: true)

  field(:station_calendar_entry_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_calendar_provider_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_calendar_provider_entry_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_reservation_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:ignored_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true)
  field(:selected_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)), required: true)
  field(:capacity_adjusted_throughput_mb_by_ground_station_id, map_of(:number), required: true)

  field(:selected_capacity_adjusted_throughput_mb_by_ground_station_id, map_of(:number),
    required: true
  )

  field(:unused_capacity_adjusted_throughput_mb_by_ground_station_id, map_of(:number),
    required: true
  )

  field(:required_downlink_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:actual_throughput_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:actual_completion_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(
    :unmatched_actual_throughput_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(
    :ambiguous_actual_throughput_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(
    :unmatched_actual_completion_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field(
    :ambiguous_actual_completion_contact_ids_by_ground_station_id,
    map_of(list_of(:stable_id)),
    required: true
  )

  field :assumptions, :object, required: true do
    field(:execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"
    )

    field(:source, :string, required: true, const: "link_capacity_report.v2")
    field(:operator_authority, :string, required: true, const: "not_granted_by_summary")
    field(:downlink_rate_mb_s, :number)

    field(
      :provider_direction_aliases,
      map_of(enum(["command", "uplink", "downlink", "tracking", "health_check"])),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match LinkCapacity provider direction aliases"
    )

    field(
      :source_station_capacity_value_paths,
      list_of(
        nested(
          Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec.SourceStationCapacityValuePaths
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
          :source_station_capacity_value_paths}},
      const_message: "must match LinkCapacity source station capacity value paths"
    )

    field(:station_availability_precedence, map_of(integer(min: 0)),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
          :station_availability_precedence}},
      const_message: "must match LinkCapacity station availability precedence"
    )

    field(
      :station_capacity_value_paths,
      list_of(
        nested(
          Orbital.Contacts.ContactPlanning.LinkCapacity.SummarySpec.SourceStationCapacityValuePaths
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
          :source_station_capacity_value_paths}},
      const_message: "must match LinkCapacity station capacity value paths"
    )

    field(
      :station_unavailable_aliases,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
           :station_unavailable_aliases}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [],
          :station_unavailable_aliases}},
      const_message: "must match LinkCapacity station unavailable aliases"
    )
  end

  field(
    :model_limits,
    list_of(
      enum({Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [], :known_limits})
    ),
    const:
      {:source, {Orbital.Contacts.ContactPlanning.LinkCapacity, :capabilities, [], :known_limits}},
    const_message: "must match link capacity capability model limits"
  )

  field(:downlink_requirement_status, :string)
  field(:actual_downlink_requirement_status, :string)
  field(:selection_utilization_status, :string)
  field(:station_calendar_entry_ids, list_of(:stable_id))
  field(:station_calendar_provider_ids, list_of(:stable_id))
  field(:station_calendar_provider_entry_ids, list_of(:stable_id))

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do: Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.summary_semantics([], path, artifact)
end
