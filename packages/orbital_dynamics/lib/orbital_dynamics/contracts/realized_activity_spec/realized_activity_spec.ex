defmodule OrbitalDynamics.CampaignPlanner.RealizedActivitySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "realized_activity.v1",
    family: "realized_activity",
    version: 1,
    nested_contracts: [],
    schema_keywords: [
      {"allOf",
       [
         %{
           "if" => %{
             "anyOf" => [
               %{"required" => ["provider"]},
               %{"required" => ["adapter"]},
               %{"required" => ["adapter_version"]},
               %{"required" => ["external_id"]}
             ]
           },
           "then" => %{
             "anyOf" => [
               %{"required" => ["trust_boundary"]},
               %{
                 "properties" => %{
                   "provenance" => %{
                     "additionalProperties" => true,
                     "properties" => %{"trust_boundary" => %{"type" => "string"}},
                     "required" => ["trust_boundary"],
                     "type" => "object"
                   }
                 },
                 "required" => ["provenance"]
               }
             ],
             "required" => ["external_id"]
           }
         }
       ]}
    ]

  schema_contract_field()
  field :id, :stable_id, required: true

  field :status,
        enum([
          "completed",
          "executed",
          "partial",
          "missed",
          "failed",
          "delayed",
          "canceled",
          "cancelled",
          "rejected"
        ]),
        required: true

  field :realized_status,
        enum([
          "completed",
          "executed",
          "partial",
          "missed",
          "failed",
          "delayed",
          "canceled",
          "cancelled",
          "rejected"
        ])

  field :feedback_status, :string
  field :source_quality, :string
  field :quality, :string
  field :planned_activity_id, :stable_id
  field :timeline_id, :stable_id
  field :actual_starts_at_s, :number
  field :actual_ends_at_s, :number
  field :completed_fraction, :number, min: 0.0, max: 1.0
  field :reason, :string
  field :received_at, :string
  field :ingested_at, :string
  field :type, :string
  field :activity_type, :string
  field :direction, :string
  field :ground_station_id, :stable_id
  field :station_id, :stable_id

  field :station, :object do
    field :ground_station_id, :stable_id
    field :id, :stable_id
    field :station_id, :stable_id
  end

  field :ground_station, :object do
    field :ground_station_id, :stable_id
    field :id, :stable_id
    field :station_id, :stable_id
  end

  field :target_id, :stable_id

  field :target, :object do
    field :id, :stable_id
    field :target_id, :stable_id
  end

  field :spacecraft_id, :stable_id
  field :satellite_id, :stable_id

  field :spacecraft, :object do
    field :id, :stable_id
    field :satellite_id, :stable_id
    field :spacecraft_id, :stable_id
  end

  field :satellite, :object do
    field :id, :stable_id
    field :satellite_id, :stable_id
    field :spacecraft_id, :stable_id
  end

  field :source_window_id, :stable_id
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
  field :battery_capacity_wh, :number, min: 0.0
  field :battery_energy_used_wh, :number, min: 0.0
  field :battery_energy_generated_wh, :number, min: 0.0
  field :battery_state_of_charge, :number, min: 0.0, max: 1.0
  field :spacecraft_available, :boolean
  field :payload_available, :boolean
  field :antenna_available, :boolean
  field :degraded, :boolean
  field :mode, :string
  field :incompatible_activity_types, list_of(:string)
  field :suppressed_activity_types, list_of(:string)
  field :collection_id, :stable_id
  field :product_id, :stable_id
  field :product_ids, list_of(:stable_id)
  field :payload_id, :stable_id
  field :instrument_id, :stable_id
  field :data_volume_mb, :number
  field :planned_data_volume_mb, :number
  field :actual_data_volume_mb, :number
  field :estimated_data_volume_mb, :number
  field :estimated_storage_mb, :number
  field :estimated_downlink_mb, :number
  field :required_downlink_mb, :number
  field :collection_ends_at_s, :number
  field :planned_delivery_at_s, :number
  field :actual_delivery_at_s, :number
  field :max_latency_s, :number
  field :planned_latency_s, :number
  field :actual_latency_s, :number
  field :planned_estimated_throughput_mb, :number
  field :actual_throughput_mb, :number
  field :target_priority, :number
  field :contact_success, :boolean
  field :contact_result, :string
  field :contact_success_factor, :number, min: 0.0, max: 1.0
  field :contact_success_factor_source, :string
  field :command_success, :boolean
  field :command_result, :string
  field :command_success_factor, :number, min: 0.0, max: 1.0
  field :command_success_factor_source, :string
  field :command_authority_status, :string
  field :required_authority, :string
  field :command_safety_status, :string
  field :command_authorized, :boolean
  field :command_safety_checked, :boolean
  field :observation_success, :boolean
  field :observation_result, :string
  field :observation_success_factor, :number, min: 0.0, max: 1.0
  field :observation_success_factor_source, :string
  field :image_quality_score, :number, min: 0.0, max: 1.0
  field :image_quality_status, :string
  field :image_quality_source, :string
  field :cloud_cover_fraction, :number, min: 0.0, max: 1.0
  field :blur_score, :number, min: 0.0, max: 1.0
  field :maneuver_success, :boolean
  field :maneuver_result, :string
  field :maneuver_success_factor, :number, min: 0.0, max: 1.0
  field :maneuver_success_factor_source, :string
  field :feedback_weight, :number
  field :feedback_weight_source, :string
  field :delta_v_km_s, vector(3)
  field :actual_delta_v_km_s, vector(3)
  field :executed_delta_v_km_s, vector(3)
  field :delta_v_magnitude_km_s, :number

  field :execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :maneuver_execution_uncertainty, :object do
    field :delta_v_3sigma_km_s, vector(3)
    field :delta_v_3sigma_magnitude_km_s, :number
    field :model, :string
    field :source, :string
    field :timing_3sigma_s, :number
  end

  field :execution_uncertainty_status, :string
  field :timing_3sigma_s, :number
  field :delta_v_3sigma_km_s, vector(3)
  field :delta_v_3sigma_magnitude_km_s, :number
  field :execution_uncertainty_source, :string
  field :pointing_mode, :string
  field :pointing_target_id, :stable_id
  field :boresight_axis, :string
  field :off_nadir_angle_deg, :number
  field :slew_angle_deg, :number
  field :slew_rate_deg_s, :number
  field :pointing_error_deg, :number
  field :pointing_status, :string
  field :pointing_model, :string
  field :pointing_source, :string
  field :pointing_confidence, :number, min: 0.0, max: 1.0
  field :attitude_mode, :string
  field :attitude_target_id, :stable_id
  field :roll_deg, :number
  field :pitch_deg, :number
  field :yaw_deg, :number
  field :attitude_error_deg, :number
  field :attitude_status, :string
  field :attitude_model, :string
  field :attitude_source, :string
  field :attitude_confidence, :number, min: 0.0, max: 1.0
  field :thermal_zone_id, :stable_id
  field :temperature_c, :number
  field :planned_temperature_c, :number
  field :actual_temperature_c, :number
  field :min_operating_temperature_c, :number
  field :max_operating_temperature_c, :number
  field :thermal_margin_c, :number
  field :thermal_status, :string
  field :thermal_model, :string
  field :thermal_source, :string
  field :thermal_confidence, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_fraction, :number, min: 0.0, max: 1.0
  field :eclipse_overlap_s, :number
  field :lighting_condition, :string
  field :lighting_condition_detail, :string
  field :lighting_condition_model, :string
  field :lighting_detail_model, :string
  field :lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]}
  field :link_protocol, :string
  field :frequency_band, :string
  field :modulation, :string
  field :coding_scheme, :string
  field :polarization, :string
  field :data_rate_mbps, :number
  field :downlink_rate_mbps, :number
  field :data_rate_mb_s, :number
  field :downlink_rate_mb_s, :number
  field :actual_data_rate_mbps, :number
  field :actual_downlink_rate_mbps, :number
  field :actual_data_rate_mb_s, :number
  field :actual_downlink_rate_mb_s, :number
  field :delivered_rate_mbps, :number
  field :received_rate_mbps, :number
  field :delivered_rate_mb_s, :number
  field :received_rate_mb_s, :number
  field :actual_duration_s, :number
  field :actual_contact_duration_s, :number
  field :contact_duration_s, :number
  field :link_margin_db, :number
  field :snr_db, :number
  field :eb_no_db, :number
  field :bit_error_rate, :number, min: 0.0, max: 1.0
  field :packet_loss_rate, :number, min: 0.0, max: 1.0
  field :frame_loss_rate, :number, min: 0.0, max: 1.0
  field :carrier_lock, :boolean
  field :symbol_lock, :boolean
  field :link_quality_status, :string
  field :provider, :string
  field :adapter, :string
  field :adapter_version, :string
  field :external_id, :stable_id
  field :trust_boundary, :string
  field :source, :map
  field :provenance, :map
  field :metadata, :map

  # Bridge (SPEC_GUIDE "Bridging"): the hand validator still owns the cross-field checks.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.CampaignPlanner.RealizedActivitySpec.Checks.validate([], path, artifact)
end
