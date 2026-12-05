defmodule OrbitalDynamics.CampaignPlanner.OptimizerContractSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "optimizer_contract.v1",
    family: "optimizer_contract",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :id, :stable_id, required: true
  field :optimizer, :string, required: true
  field :objective, :string, required: true
  field :selection_policy, :string, required: true
  field :candidate_count, :integer, required: true, min: 0
  field :ranked_timeline_count, :integer, required: true, min: 0
  field :selected_activity_count, :integer, required: true, min: 0
  field :selected_activity_ids, list_of(:stable_id), required: true
  field :assumptions, :map, required: true
  field :candidate_activity_ids, list_of(:stable_id)
  field :ranked_scenario_ids, list_of(:stable_id)
  field :score_term_keys, list_of(:string)
  field :deterministic_ordering, list_of(:string)
  field :preserved_lineage_fields, list_of(:string)
  field :constraints, :map
  field :scoring_policy, :map
  field :known_limits, list_of(:string)

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.OptimizerContractSpec.Checks.validate_semantics(
        [],
        path,
        artifact
      )
end
