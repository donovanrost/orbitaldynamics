defmodule Orbital.Contacts.ContactPlanning.ContactAllocation.StationPressureSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_allocation_station_pressure_summary.v2",
    family: "contact_allocation_station_pressure_summary",
    version: 2,
    nested_contracts: ["contact_allocation_report.v2"]

  schema_contract_field(description: nil)

  field(:model, :string,
    required: true,
    const: "artifact_only_contact_allocation_station_pressure_summary"
  )

  field(:source_artifact_type, enum(["contact_allocation_report.v2"]), required: true)
  field(:input_contact_count, :integer, required: true, min: 0)
  field(:station_pressure_contact_count, :integer, required: true, min: 0)
  field(:station_pressure_review_contact_count, :integer, required: true, min: 0)
  field(:station_pressure_contact_ids, list_of(:stable_id), required: true)
  field(:station_pressure_review_contact_ids, list_of(:stable_id), required: true)

  field(:station_pressure_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0)),
    required: true
  )

  field(:station_pressure_contact_ids_by_availability, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_pressure_contact_counts_by_availability, map_of(integer(min: 0)), required: true)

  field(:station_pressure_contact_ids_by_precedence_availability, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0)),
    required: true
  )

  field(:station_pressure_contact_ids_by_precedence_rank, map_of(list_of(:stable_id)),
    required: true
  )

  field(:station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0)),
    required: true
  )

  field(
    :rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field(
    :review_rows,
    list_of(nested(Orbital.Contacts.ContactPlanning.ContactAllocation.ReportSpec.Rows)),
    required: true
  )

  field :assumptions, :object, required: true do
    field(:execution_boundary, :string,
      required: true,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"
    )

    field(:source, :string, required: true, const: "contact_allocation_report.v2")

    field(:operator_authority, :string,
      required: true,
      const: "not_granted_by_station_pressure_summary"
    )

    field(:provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match ContactAllocation provider direction aliases"
    )

    field(:station_availability_precedence, map_of(integer(min: 0)),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :station_availability_precedence}},
      const_message: "must match ContactAllocation station availability precedence"
    )

    field(
      :station_blocking_availability,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
           :station_blocking_availability}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :station_blocking_availability}},
      const_message: "must match ContactAllocation station blocking availability"
    )

    field(
      :station_unavailable_aliases,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
           :station_unavailable_aliases}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [],
          :station_unavailable_aliases}},
      const_message: "must match ContactAllocation station unavailable aliases"
    )
  end

  field(:source, :string)
  field(:station_pressure_contact_ids_by_status, map_of(list_of(:stable_id)))
  field(:station_pressure_contact_counts_by_status, map_of(integer(min: 0)))

  field(
    :station_pressure_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id)))
  )

  field(
    :model_limits,
    list_of(
      enum({Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [], :known_limits})
    ),
    const:
      {:source,
       {Orbital.Contacts.ContactPlanning.ContactAllocation, :capabilities, [], :known_limits}},
    const_message: "must match contact allocation model limits"
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.semantics(
        [],
        path,
        artifact,
        "contact_allocation_station_pressure_summary.v2"
      )
end
