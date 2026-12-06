defmodule OrbitalDynamics.Timeline.ActivityStateSpec.RealizedActivity do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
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

  field(:id, :stable_id, required: true)
  field(:activity_type, :string)
  field(:actual_contact_duration_s, :number)
  field(:actual_data_rate_mb_s, :number)
  field(:actual_data_rate_mbps, :number)
  field(:actual_data_volume_mb, :number)
  field(:actual_delivery_at_s, :number)
  field(:actual_delta_v_km_s, vector(3))
  field(:actual_downlink_rate_mb_s, :number)
  field(:actual_downlink_rate_mbps, :number)
  field(:actual_duration_s, :number)
  field(:actual_ends_at_s, :number)
  field(:actual_latency_s, :number)
  field(:actual_starts_at_s, :number)
  field(:actual_temperature_c, :number)
  field(:actual_throughput_mb, :number)
  field(:adapter, :string)
  field(:adapter_version, :string)
  field(:antenna_available, :boolean)
  field(:attitude_confidence, :number, min: 0.0, max: 1.0)
  field(:attitude_error_deg, :number)
  field(:attitude_mode, :string)
  field(:attitude_model, :string)
  field(:attitude_source, :string)
  field(:attitude_status, :string)
  field(:attitude_target_id, :stable_id)
  field(:battery_capacity_wh, :number)
  field(:battery_energy_generated_wh, :number, min: 0.0)
  field(:battery_energy_used_wh, :number)
  field(:battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:bit_error_rate, :number, min: 0.0, max: 1.0)
  field(:blur_score, :number, min: 0.0, max: 1.0)
  field(:boresight_axis, :string)
  field(:carrier_lock, :boolean)
  field(:cloud_cover_fraction, :number, min: 0.0, max: 1.0)
  field(:coding_scheme, :string)
  field(:collection_ends_at_s, :number)
  field(:collection_id, :stable_id)
  field(:command_authority_status, :string)
  field(:command_authorized, :boolean)
  field(:command_result, :string)
  field(:command_safety_checked, :boolean)
  field(:command_safety_status, :string)
  field(:command_success, :boolean)
  field(:command_success_factor, :number, min: 0.0, max: 1.0)
  field(:command_success_factor_source, :string)
  field(:completed_fraction, :number, min: 0.0, max: 1.0)
  field(:contact_duration_s, :number)
  field(:contact_result, :string)
  field(:contact_success, :boolean)
  field(:contact_success_factor, :number, min: 0.0, max: 1.0)
  field(:contact_success_factor_source, :string)
  field(:data_rate_mb_s, :number)
  field(:data_rate_mbps, :number)
  field(:data_volume_mb, :number)
  field(:degraded, :boolean)
  field(:delivered_rate_mb_s, :number)
  field(:delivered_rate_mbps, :number)
  field(:delta_v_3sigma_km_s, vector(3))
  field(:delta_v_3sigma_magnitude_km_s, :number)
  field(:delta_v_km_s, vector(3))
  field(:delta_v_magnitude_km_s, :number)
  field(:direction, :string)
  field(:downlink_margin, :number, min: 0.0, max: 1.0)
  field(:downlink_rate_mb_s, :number)
  field(:downlink_rate_mbps, :number)
  field(:eb_no_db, :number)
  field(:eclipse_overlap_fraction, :number, min: 0.0, max: 1.0)
  field(:eclipse_overlap_s, :number)
  field(:estimated_data_volume_mb, :number)
  field(:estimated_downlink_mb, :number)
  field(:estimated_storage_mb, :number)
  field(:executed_delta_v_km_s, vector(3))

  field :execution_uncertainty, :object do
    field(:delta_v_3sigma_km_s, vector(3))
    field(:delta_v_3sigma_magnitude_km_s, :number)
    field(:model, :string)
    field(:source, :string)
    field(:timing_3sigma_s, :number)
  end

  field(:execution_uncertainty_source, :string)
  field(:execution_uncertainty_status, :string)
  field(:external_id, :stable_id)
  field(:feedback_weight, :number)
  field(:feedback_weight_source, :string)
  field(:frame_loss_rate, :number, min: 0.0, max: 1.0)
  field(:frequency_band, :string)
  field(:fuel_margin, :number, min: 0.0, max: 1.0)

  field :ground_station, :object do
    field(:ground_station_id, :stable_id)
    field(:id, :stable_id)
    field(:station_id, :stable_id)
  end

  field(:ground_station_id, :stable_id)
  field(:image_quality_score, :number, min: 0.0, max: 1.0)
  field(:image_quality_source, :string)
  field(:image_quality_status, :string)
  field(:incompatible_activity_types, list_of(:string))
  field(:instrument_id, :stable_id)
  field(:lighting_condition, :string)
  field(:lighting_condition_detail, :string)
  field(:lighting_condition_model, :string)
  field(:lighting_confidence, :json_term, schema: %{"type" => ["number", "string"]})
  field(:lighting_detail_model, :string)
  field(:link_margin_db, :number)
  field(:link_protocol, :string)
  field(:link_quality_status, :string)

  field :maneuver_execution_uncertainty, :object do
    field(:delta_v_3sigma_km_s, vector(3))
    field(:delta_v_3sigma_magnitude_km_s, :number)
    field(:model, :string)
    field(:source, :string)
    field(:timing_3sigma_s, :number)
  end

  field(:maneuver_result, :string)
  field(:maneuver_success, :boolean)
  field(:maneuver_success_factor, :number, min: 0.0, max: 1.0)
  field(:maneuver_success_factor_source, :string)
  field(:max_latency_s, :number)
  field(:max_operating_temperature_c, :number)
  field(:metadata, :map, schema: %{"additionalProperties" => true})
  field(:min_operating_temperature_c, :number)
  field(:mode, :string)
  field(:modulation, :string)
  field(:observation_result, :string)
  field(:observation_success, :boolean)
  field(:observation_success_factor, :number, min: 0.0, max: 1.0)
  field(:observation_success_factor_source, :string)
  field(:off_nadir_angle_deg, :number)
  field(:packet_loss_rate, :number, min: 0.0, max: 1.0)
  field(:payload_available, :boolean)
  field(:payload_id, :stable_id)
  field(:pitch_deg, :number)
  field(:planned_activity_id, :stable_id)
  field(:planned_data_volume_mb, :number)
  field(:planned_delivery_at_s, :number)
  field(:planned_estimated_throughput_mb, :number)
  field(:planned_latency_s, :number)
  field(:planned_temperature_c, :number)
  field(:pointing_confidence, :number, min: 0.0, max: 1.0)
  field(:pointing_error_deg, :number)
  field(:pointing_mode, :string)
  field(:pointing_model, :string)
  field(:pointing_source, :string)
  field(:pointing_status, :string)
  field(:pointing_target_id, :stable_id)
  field(:polarization, :string)
  field(:power_margin, :number, min: 0.0, max: 1.0)
  field(:product_id, :stable_id)
  field(:product_ids, list_of(:stable_id))

  field :provenance, :object do
    field(:trust_boundary, :string)
  end

  field(:provider, :string)
  field(:reason, :string)
  field(:received_rate_mb_s, :number)
  field(:received_rate_mbps, :number)
  field(:required_authority, :string)
  field(:required_downlink_mb, :number)
  field(:resource_blocking_dimension, :string)
  field(:resource_id, :stable_id)
  field(:resource_provenance, :map, schema: %{"additionalProperties" => true})
  field(:resource_source_quality, :string)
  field(:resource_trust_boundary, :string)
  field(:resource_trust_boundary_status, :string)
  field(:roll_deg, :number)

  field :satellite, :object do
    field(:id, :stable_id)
    field(:satellite_id, :stable_id)
    field(:spacecraft_id, :stable_id)
  end

  field(:satellite_id, :stable_id)
  field(:schema_contract, :string, const: "realized_activity.v1")
  field(:slew_angle_deg, :number)
  field(:slew_rate_deg_s, :number)
  field(:snr_db, :number)
  field(:source, :map, schema: %{"additionalProperties" => true})
  field(:source_window_id, :stable_id)

  field :spacecraft, :object do
    field(:id, :stable_id)
    field(:satellite_id, :stable_id)
    field(:spacecraft_id, :stable_id)
  end

  field(:spacecraft_available, :boolean)
  field(:spacecraft_id, :stable_id)

  field :station, :object do
    field(:ground_station_id, :stable_id)
    field(:id, :stable_id)
    field(:station_id, :stable_id)
  end

  field(:station_id, :stable_id)

  field(
    :status,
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
  )

  field(:storage_margin, :number, min: 0.0, max: 1.0)
  field(:suppressed_activity_types, list_of(:string))
  field(:symbol_lock, :boolean)

  field :target, :object do
    field(:id, :stable_id)
    field(:target_id, :stable_id)
  end

  field(:target_id, :stable_id)
  field(:target_priority, :number)
  field(:temperature_c, :number)
  field(:thermal_confidence, :number, min: 0.0, max: 1.0)
  field(:thermal_margin_c, :number)
  field(:thermal_model, :string)
  field(:thermal_source, :string)
  field(:thermal_status, :string)
  field(:thermal_zone_id, :stable_id)
  field(:timeline_id, :stable_id)
  field(:timing_3sigma_s, :number)
  field(:trust_boundary, :string)
  field(:type, :string)
  field(:yaw_deg, :number)
end
