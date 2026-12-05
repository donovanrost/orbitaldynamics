defmodule OrbitalDynamics.OrbitData.ManeuverExecutionDeltaSpec do
  @moduledoc """
  `maneuver_execution_delta.v1`: one executed-maneuver delta row.
  """

  use OrbitalDynamics.Artifact.Spec,
    contract: "maneuver_execution_delta.v1",
    family: "maneuver_execution_delta",
    version: 1,
    schema_keywords: [anyOf: OrbitalDynamics.OrbitData.TrustBoundary.schema_any_of()]

  alias OrbitalDynamics.OrbitData.TrustBoundary

  schema_contract_field required: :standalone
  field :activity_id, :stable_id, required: true
  field :status, :string, required: true
  field :source, :map, required: true
  field :quality, :map, required: true
  field :epoch_s, :number
  field :delta_v_km_s, vector(3)
  field :trust_boundary, :string

  field :provenance, :object do
    field :trust_boundary, :string
  end

  field :metadata, :object do
    field :input_format, :string
    field :source_format, :string
    field :maneuver_index, :integer
    field :maneuver_count, :integer
    field :maneuver_metadata_status, :string
    field :maneuver_epoch_ignition, :string
    field :maneuver_reference_frame, :string
    field :maneuver_duration_s, :number
    field :maneuver_delta_mass_kg, :number
    field :maneuver_delta_v_source, :string
    field :no_propagation_status, :string
  end

  @doc false
  def semantic_checks(row, path),
    do: TrustBoundary.row_issues(row, path, "maneuver_execution_delta.v1")
end
