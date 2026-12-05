defmodule OrbitalDynamics.CandidateRefresh.RefreshedWindowSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "refreshed_window.v1",
    family: "refreshed_window",
    version: 1,
    nested_contracts: []

  field :schema_contract, :string, required: true, const: "refreshed_window.v1"
  field :id, :stable_id, required: true
  field :type, :string, required: true
  field :scenario_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :target_id, :stable_id
  field :ground_station_id, :stable_id
  field :sample_count, :integer, min: 0
  field :minimum_elevation_deg, :number
  field :max_elevation_deg, :number
  field :target_priority, :number
  field :assumptions, :map

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CandidateRefreshWindowContracts.validate_refreshed_window_semantics(
        [],
        path,
        artifact
      )
end
