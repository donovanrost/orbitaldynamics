defmodule Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_intent_summary.v2",
    family: "contact_intent_summary",
    version: 2,
    nested_contracts: ["contact_intent.v2"]

  alias Orbital.Contacts.ContactPlanning.ContactIntent

  @model_limits {ContactIntent, :model_limits, []}
  @directions {ContactIntent, :capabilities, [], :directions}

  schema_contract_field()
  field(:model, :string, required: true, const: "artifact_only_contact_intent_summary")
  field(:source_artifact_type, :string, required: true, const: "contact_intent.v2")
  field(:contact_intent_count, :integer, required: true, min: 0)
  field(:capacity_pack_required_contact_count, :integer, required: true, min: 0)

  field(:capacity_pack_required_capacity_fraction, :number,
    required: true,
    min: 0,
    nullable: true
  )

  field(:capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(:number),
    required: true,
    nullable: true
  )

  field(
    :capacity_pack_required_capacity_fraction_by_direction_and_ground_station_id,
    map_of(map_of(number(min: 0.0))),
    required: true,
    nullable: true
  )

  field(:required_capacity_fraction_source_counts, map_of(integer(min: 0)),
    required: true,
    nullable: true
  )

  field(:required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id)),
    required: true,
    nullable: true
  )

  field(:contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true,
    nullable: true
  )

  field(:contact_ids_by_direction_and_ground_station_id, map_of(map_of(list_of(:stable_id))),
    required: true,
    nullable: true
  )

  field(:capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)),
    required: true,
    nullable: true
  )

  field(
    :capacity_pack_contact_ids_by_direction_and_ground_station_id,
    map_of(map_of(list_of(:stable_id))),
    required: true,
    nullable: true
  )

  field(:ground_station_ids, list_of(:stable_id), required: true)
  field(:directions, list_of(enum(@directions)), required: true)

  field :assumptions, :object, required: true do
    field(:execution_boundary, :string,
      const: "artifact_only_no_provider_reservation_or_schedule_mutation"
    )

    field(
      :required_capacity_fraction_source_values,
      list_of(
        enum(
          {Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks,
           :required_capacity_fraction_source_values, []}
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks,
          :required_capacity_fraction_source_values, []}},
      const_message: "must match ContactIntent required capacity fraction source values"
    )

    field(
      :required_capacity_value_paths,
      list_of(
        nested(
          Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.RequiredCapacityValuePaths
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks,
          :required_capacity_value_path_assumptions, []}},
      const_message: "must match ContactIntent required capacity value paths"
    )

    field(:source_artifact_type, :string, const: "contact_intent.v2")

    field(
      :station_capacity_value_paths,
      list_of(
        nested(
          Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.RequiredCapacityValuePaths
        )
      ),
      const:
        {:source,
         {Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks,
          :station_capacity_value_path_assumptions, []}},
      const_message: "must match ContactIntent station capacity value paths"
    )
  end

  field(:capacity_pack_required_capacity_fraction_by_direction, map_of(number(min: 0.0)),
    nullable: true
  )

  field(:contact_ids_by_direction, map_of(list_of(:stable_id)), nullable: true)
  field(:capacity_pack_contact_ids_by_direction, map_of(list_of(:stable_id)), nullable: true)
  field(:direction_counts, map_of(integer(min: 0)))

  field :direction_routing, map_of(:object) do
    field(:capacity_pack_contact_ids, list_of(:stable_id))
    field(:capacity_pack_contact_ids_by_ground_station, map_of(list_of(:stable_id)))
    field(:capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id)))
    field(:capacity_pack_required_capacity_fraction, :number, min: 0.0)
    field(:capacity_pack_required_capacity_fraction_by_ground_station, map_of(number(min: 0.0)))

    field(
      :capacity_pack_required_capacity_fraction_by_ground_station_id,
      map_of(number(min: 0.0))
    )

    field(:contact_count, :integer, min: 0)
    field(:contact_ids, list_of(:stable_id))
    field(:contact_ids_by_ground_station, map_of(list_of(:stable_id)))
    field(:contact_ids_by_ground_station_id, map_of(list_of(:stable_id)))
    field(:ground_station_ids, list_of(:stable_id))
  end

  field(:model_limits, list_of(enum(@model_limits)),
    const: {:source, @model_limits},
    const_message: "must match contact intent model limits"
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): the routing and consistency checks of the old
  # validator, moved to orbital_planning with it. Primitive checks run first (derived above).
  def semantic_checks(summary, path),
    do:
      Orbital.Contacts.ContactPlanning.ContactIntent.SummarySpec.Checks.validate_summary(
        [],
        path,
        summary
      )
end
