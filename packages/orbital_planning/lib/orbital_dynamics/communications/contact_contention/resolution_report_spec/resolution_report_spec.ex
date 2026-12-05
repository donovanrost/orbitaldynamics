defmodule OrbitalDynamics.Communications.ContactContention.ResolutionReportSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "contact_contention_resolution_report.v1",
    family: "contact_contention_resolution_report",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :model, :string, required: true, const: "deterministic_contact_contention_recommendation"

  field :policy, :object, required: true do
    field :action, :string
    field :ignored_policy_input, :string
    field :ignored_priority_override_contact_ids, list_of(:stable_id)
    field :ignored_priority_override_count, :integer, min: 0
    field :ignored_priority_override_input, :string
    field :ignored_priority_override_keys, list_of(:string)
    field :ignored_tie_breakers, list_of(:string)
    field :policy_warnings, list_of(:string)
    field :priority_fields, list_of(:string)
    field :priority_override_contact_ids, list_of(:stable_id)
    field :priority_override_count, :integer, min: 0
    field :priority_overrides, map_of(:number)
    field :requested_priority_fields, list_of(:string)
    field :requested_selection_rule, :string
    field :selection_rule, :string
    field :tie_breakers, list_of(:string)
  end

  field :conflict_group_count, :integer, required: true, min: 0
  field :recommendation_count, :integer, required: true, min: 0

  field :recommendations,
        list_of(
          nested(
            OrbitalDynamics.Communications.ContactContention.ResolutionReportSpec.Recommendations
          )
        ),
        required: true

  field :assumptions, :map

  field :model_limits,
        list_of(
          enum(
            {OrbitalDynamics.Communications.ContactContention, :capabilities, [], :known_limits}
          )
        ),
        const:
          {:source,
           {OrbitalDynamics.Communications.ContactContention, :capabilities, [], :known_limits}},
        const_message: "must match contact contention resolution report model limits"

  # Transitional bridge (SPEC_GUIDE "Bridging"): cross-field checks that still live in the
  # hand-written validator, moved to orbital_planning with it. Primitive checks run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Communications.ContactContention.Checks.contention_resolution_semantics(
        [],
        path,
        artifact
      )
end
