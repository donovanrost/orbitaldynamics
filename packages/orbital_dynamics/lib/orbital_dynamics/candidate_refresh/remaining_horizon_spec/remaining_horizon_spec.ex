defmodule OrbitalDynamics.CandidateRefresh.RemainingHorizonSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "remaining_horizon.v1",
    family: "remaining_horizon",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "remaining_horizon.v1"
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :output_step_s, :number, required: true

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CandidateRefreshWindowContracts.validate_remaining_horizon_semantics(
        [],
        path,
        artifact
      )
end
