defmodule OrbitalDynamics.Activity.PlannedActivitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "planned_activity.v1",
    family: "planned_activity",
    version: 1,
    nested_contracts: [],
    schema_keywords: [{"anyOf", [%{"required" => ["type"]}, %{"required" => ["activity_type"]}]}]

  field :id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true
  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  schema_contract_field(required: false)
  field :type, :string
  field :activity_type, :string
  field :ground_station_id, :stable_id
  field :direction, enum({OrbitalDynamics.Activity, :capabilities, [], :contact_directions})
  field :timeline_id, :stable_id
  field :spacecraft_id, :stable_id
  field :resource_id, :stable_id
  field :resource_source_quality, :string
  field :resource_trust_boundary, :string
  field :resource_trust_boundary_status, :string
  field :resource_provenance, :map
  field :resource_blocking_dimension, :string
  field :fuel_margin, :number, min: 0.0, max: 1.0
  field :power_margin, :number, min: 0.0, max: 1.0
  field :storage_margin, :number, min: 0.0, max: 1.0
  field :downlink_margin, :number, min: 0.0, max: 1.0
  field :spacecraft_available, :boolean
  field :payload_available, :boolean
  field :degraded, :boolean
  field :mode, :string
  field :product_ids, list_of(:stable_id)
  field :data_volume_mb, :number
  field :link_protocol, :string
  field :frequency_band, :string
  field :modulation, :string
  field :coding_scheme, :string
  field :polarization, :string
  field :data_rate_mbps, :number
  field :downlink_rate_mbps, :number
  field :data_rate_mb_s, :number
  field :downlink_rate_mb_s, :number
  field :link_margin_db, :number
  field :snr_db, :number
  field :eb_no_db, :number
  field :bit_error_rate, :number
  field :packet_loss_rate, :number
  field :frame_loss_rate, :number
  field :carrier_lock, :boolean
  field :symbol_lock, :boolean
  field :link_quality_status, :string
  field :thermal_margin_c, :number
  field :dependency_activity_ids, list_of(:stable_id)
  field :exclusive_with_timeline_ids, list_of(:stable_id)
  field :suppressed_activity_types, list_of(:string)
  field :source_window_id, :stable_id
  field :source_window, nested(OrbitalDynamics.Planning.ArtifactFragments.SourceWindow)

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end

  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string

  field :execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :cadence_import, :object do
    field :external_id, :stable_id, required: true
    field :activity_type, :string, required: true
    field :schema_contract, :string, const: "planned_activity.v1"
  end

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.PlannedActivityContracts.validate_semantics([], path, artifact)
end
