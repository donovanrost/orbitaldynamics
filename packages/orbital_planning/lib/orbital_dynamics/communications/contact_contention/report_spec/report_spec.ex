defmodule OrbitalDynamics.Communications.ContactContention.ReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_contention_report.v1",
    family: "contact_contention_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "single_station_interval_overlap"
  field :input_contact_count, :integer, required: true, min: 0
  field :conflicted_contact_count, :integer, required: true, min: 0
  field :conflict_group_count, :integer, required: true, min: 0

  field :conflict_groups,
        list_of(
          nested(OrbitalDynamics.Communications.ContactContention.ReportSpec.ConflictGroups)
        ),
        required: true

  field :assumptions, :object do
    field :command_contact_directions,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :command_contact_directions}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :command_contact_directions}},
          const_message: "must match ContactContention command contact directions"

    field :contact_directions,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :contact_directions}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :contact_directions}},
          const_message: "must match ContactContention contact directions"

    field :contact_stable_identity_fields,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :contact_stable_identity_fields}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :contact_stable_identity_fields}},
          const_message: "must match ContactContention contact stable identity fields"

    field :contact_types,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :contact_types}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [], :contact_types}},
          const_message: "must match ContactContention contact types"

    field :default_resolution_priority_fields,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :default_resolution_priority_fields}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :default_resolution_priority_fields}},
          const_message: "must match ContactContention default resolution priority fields"

    field :provider_direction_aliases, map_of(:string),
      const:
        {:source,
         {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
          :provider_direction_aliases}},
      const_message: "must match ContactContention provider direction aliases"

    field :provider_result_map_value_keys,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :provider_result_map_value_keys}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :provider_result_map_value_keys}},
          const_message: "must match ContactContention provider result map value keys"

    field :required_capacity_fraction_source_values,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :required_capacity_fraction_source_values}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :required_capacity_fraction_source_values}},
          const_message: "must match ContactContention required capacity fraction source values"

    field :required_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.ContactContention.ReportSpec.RequiredCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :required_capacity_value_paths}},
          const_message: "must match ContactContention required capacity value paths"

    field :resolution_priority_override_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :resolution_priority_override_aliases}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :resolution_priority_override_aliases}},
          const_message: "must match ContactContention resolution priority override aliases"

    field :resolution_selection_rules,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :resolution_selection_rules}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :resolution_selection_rules}},
          const_message: "must match ContactContention resolution selection rules"

    field :resolution_tie_breakers,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :resolution_tie_breakers}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :resolution_tie_breakers}},
          const_message: "must match ContactContention resolution tie breakers"

    field :row_review_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :row_review_statuses}
            )
          ),
          const: ["operator_review_required"],
          const_message: "must match ContactContention row review statuses"

    field :source_station_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.ContactContention.ReportSpec.RequiredCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :source_station_capacity_value_paths}},
          const_message: "must match ContactContention source station capacity value paths"

    field :station_availability_precedence, map_of(integer(min: 0)),
      const:
        {:source,
         {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
          :station_availability_precedence}},
      const_message: "must match ContactContention station availability precedence"

    field :station_capacity_value_paths,
          list_of(
            nested(
              OrbitalDynamics.Communications.ContactContention.ReportSpec.RequiredCapacityValuePaths
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :source_station_capacity_value_paths}},
          const_message: "must match ContactContention station capacity value paths"

    field :station_reservation_priority_match_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :station_reservation_priority_match_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :station_reservation_priority_match_statuses}},
          const_message:
            "must match ContactContention station reservation priority match statuses"

    field :station_reservation_priority_statuses,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :station_reservation_priority_statuses}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :station_reservation_priority_statuses}},
          const_message: "must match ContactContention station reservation priority statuses"

    field :station_unavailable_aliases,
          list_of(
            enum(
              {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
               :station_unavailable_aliases}
            )
          ),
          const:
            {:source,
             {OrbitalDynamics.Communications.ContactContention, :capabilities, [],
              :station_unavailable_aliases}},
          const_message: "must match ContactContention station unavailable aliases"
  end

  field :provenance, :map

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Communications.ContactContention, :capabilities, [], :known_limits}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Communications.ContactContention, :capabilities, [], :known_limits}},
        const_message: "must match contact contention report model limits"

  field :duplicate_contact_candidate_count, :integer, min: 0
  field :duplicate_contact_id_count, :integer, min: 0
  field :invalid_contact_input_count, :integer, min: 0
  field :invalid_contact_input_ids, list_of(:stable_id)

  field :invalid_contact_inputs, :json_term,
    schema: %{"items" => %{"additionalProperties" => true, "type" => "object"}, "type" => "array"}

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Communications.ContactContention.Checks.contention_semantics(
        [],
        path,
        artifact
      )
end
