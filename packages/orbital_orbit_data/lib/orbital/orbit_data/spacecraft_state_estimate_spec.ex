defmodule Orbital.OrbitData.SpacecraftStateEstimateSpec do
  @moduledoc """
  `spacecraft_state_estimate.v1`: one accepted spacecraft state row.
  """

  use Orbital.Artifact.Spec,
    contract: "spacecraft_state_estimate.v1",
    family: "spacecraft_state_estimate",
    version: 1,
    schema_keywords: [anyOf: Orbital.OrbitData.TrustBoundary.schema_any_of()]

  alias Orbital.OrbitData.TrustBoundary

  schema_contract_field required: :standalone
  field :spacecraft_id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true

  field :epoch, :object, required: true do
    field :seconds, :integer, required: true
    field :femtoseconds, :integer, required: true
    field :scale, :string, required: true
  end

  field :frame, :string, required: true

  field :state_vector, :object, required: true do
    field :position_km, vector(3), required: true
    field :velocity_km_s, vector(3), required: true
  end

  field :source, :map, required: true

  field :quality, :object, required: true do
    field :level, :string
    field :position_sigma_km, vector(3)
    field :velocity_sigma_km_s, vector(3)
    field :covariance_reference_frame, :string
    field :covariance_status, :string
  end

  field :trust_boundary, :string

  field :provenance, :object do
    field :trust_boundary, :string
  end

  field :metadata, :object do
    field :input_format, :string
    field :ccsds_opm_version, :string
    field :ccsds_oem_version, :string
    field :object_name, :string
    field :object_id, :string
    field :center_name, :string
    field :ref_frame, :string
    field :time_system, :string
    field :interpolation, :string
    field :interpolation_degree, :string
    field :sample_index, :integer
    field :sample_epoch, :string
    field :covariance_reference_frame, :string
  end

  @doc false
  def semantic_checks(row, path),
    do: TrustBoundary.row_issues(row, path, "spacecraft_state_estimate.v1")
end
