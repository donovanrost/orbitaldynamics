defmodule Orbital.Contacts.ContactPlanning.ContactContention.ResolutionSummarySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_contention_resolution_summary.v2",
    family: "contact_contention_resolution_summary",
    version: 2,
    nested_contracts: ["contact_contention_resolution_report.v2"]

  schema_contract_field(description: nil)

  field(:model, :string,
    required: true,
    const: "artifact_only_contact_contention_resolution_summary"
  )

  field(:source_artifact_type, enum(["contact_contention_resolution_report.v2"]), required: true)
  field(:conflict_group_count, :integer, required: true, min: 0)
  field(:recommendation_count, :integer, required: true, min: 0)

  field :policy, :object, required: true do
    field(:action, :string)
    field(:ignored_policy_input, :string)
    field(:ignored_priority_override_contact_ids, list_of(:stable_id))
    field(:ignored_priority_override_count, :integer, min: 0)
    field(:ignored_priority_override_input, :string)
    field(:ignored_priority_override_keys, list_of(:string))
    field(:ignored_tie_breakers, list_of(:string))
    field(:policy_warnings, list_of(:string))
    field(:priority_fields, list_of(:string))
    field(:priority_override_contact_ids, list_of(:stable_id))
    field(:priority_override_count, :integer, min: 0)
    field(:priority_overrides, map_of(:number))
    field(:requested_priority_fields, list_of(:string))
    field(:requested_selection_rule, :string)
    field(:selection_rule, :string)
    field(:tie_breakers, list_of(:string))
  end

  field(:recommendation_group_ids, list_of(:stable_id), required: true)
  field(:review_group_ids, list_of(:stable_id), required: true)
  field(:selected_contact_ids, list_of(:stable_id), required: true)
  field(:selected_contact_ids_by_group_id, map_of(list_of(:stable_id)), required: true)
  field(:deferred_contact_ids, list_of(:stable_id), required: true)
  field(:deferred_contact_ids_by_group_id, map_of(list_of(:stable_id)), required: true)
  field(:ambiguous_group_ids, list_of(:stable_id), required: true)
  field(:ambiguous_duplicate_contact_ids, list_of(:stable_id), required: true)
  field(:ambiguous_duplicate_contact_ids_by_group_id, map_of(list_of(:stable_id)), required: true)
  field(:review_contact_ids, list_of(:stable_id), required: true)
  field(:review_contact_ids_by_group_id, map_of(list_of(:stable_id)), required: true)
  field(:review_recommendation_count, :integer, required: true, min: 0)
  field(:resource_scope_counts, map_of(integer(min: 0)), required: true)
  field(:selected_contact_ids_by_resource_scope, map_of(list_of(:stable_id)), required: true)
  field(:deferred_contact_ids_by_resource_scope, map_of(list_of(:stable_id)), required: true)
  field(:review_contact_ids_by_resource_scope, map_of(list_of(:stable_id)), required: true)
  field(:selection_reason_counts, map_of(integer(min: 0)), required: true)
  field(:selected_contact_ids_by_selection_reason, map_of(list_of(:stable_id)), required: true)
  field(:action_counts, map_of(integer(min: 0)), required: true)
  field(:review_contact_ids_by_action, map_of(list_of(:stable_id)), required: true)

  field(:capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0)),
    required: true,
    nullable: true
  )

  field(:required_capacity_fraction_source_counts, map_of(integer(min: 0)), required: true)

  field(:required_capacity_fraction_contact_ids_by_source, map_of(list_of(:stable_id)),
    required: true
  )

  field(:assumptions, :map, required: true)

  field(
    :model_limits,
    list_of(
      enum({Orbital.Contacts.ContactPlanning.ContactContention, :capabilities, [], :known_limits})
    ),
    const:
      {:source,
       {Orbital.Contacts.ContactPlanning.ContactContention, :capabilities, [], :known_limits}},
    const_message: "must match contact contention resolution summary model limits"
  )

  field(:capacity_pack_required_capacity_fraction, :number, min: 0)
  field(:capacity_pack_selected_required_capacity_fraction, :number, min: 0)
  field(:capacity_pack_deferred_required_capacity_fraction, :number, min: 0)
  field(:capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0)))

  field(
    :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
    map_of(number(min: 0.0))
  )

  field(
    :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
    map_of(number(min: 0.0))
  )

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      Orbital.Contacts.ContactPlanning.ContactContention.Checks.contention_resolution_summary_semantics(
        [],
        path,
        artifact
      )
end
