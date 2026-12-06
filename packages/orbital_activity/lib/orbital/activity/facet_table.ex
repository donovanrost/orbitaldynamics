defmodule Orbital.Activity.FacetTable do
  @moduledoc """
  The declared field table of the optional activity facets, and the struct defaults derived
  from it.

  The facet struct modules (`Orbital.Activity.Contact`, `Link`, `Resource`, `Observation`,
  `ThermalPointing`) build their structs from `defaults/1` at compile time; the codec and
  validation engine that interprets the table is `Orbital.Activity.Facets`. The table lives
  here so the struct modules do not depend on the engine that names them.

  Every field is `name: {kind, options}`; see `Orbital.Activity.Facets` for the kinds and
  options.
  """

  @table [
    contact: [
      station_availability: {:scalar, [named: true]},
      station_calendar_entry_id: {:stable_id, []},
      station_calendar_provider_id: {:stable_id, []},
      station_calendar_provider_entry_id: {:stable_id, []},
      station_calendar_directions: {:scalar_list, [noun: "direction labels"]},
      station_calendar_status: {:scalar, [named: true]},
      station_calendar_trust_boundary_status: {:scalar, [named: true]},
      source_station_calendar_entry: {:map, [named: true]},
      source_station_calendar_overlaps:
        {:map_list, [noun: "source station-calendar overlap maps"]},
      station_calendar_overlap_count: {:non_neg_integer, []},
      station_calendar_overlap_entry_ids: {:id_list, [noun: "station-calendar entry ids"]},
      station_calendar_overlap_availabilities:
        {:scalar_list, [noun: "station-calendar availability labels"]},
      station_calendar_entry_ambiguous: {:boolean, [named: true]},
      station_calendar_ambiguous_entry_count: {:non_neg_integer, []},
      station_calendar_ambiguous_entry_ids: {:id_list, [noun: "station-calendar entry ids"]},
      station_contention_status: {:scalar, [named: true]},
      station_calendar_reservation_overlap_count: {:non_neg_integer, []},
      station_calendar_reservation_expires_at_s: {:non_neg_number_list, []},
      station_calendar_reservation_ids: {:id_list, [noun: "station reservation ids"]},
      station_calendar_reserved_by: {:scalar_list, [noun: "reservation owner labels"]},
      station_calendar_reservation_statuses: {:scalar_list, [noun: "reservation status labels"]},
      station_reservation_id: {:stable_id, []},
      station_reservation_expires_at_s: {:non_neg_number, []},
      station_reserved_by: {:scalar, [named: true]},
      station_reservation_status: {:scalar, [named: true]},
      station_reservation_match_status: {:scalar, [named: true]},
      capacity_fraction: {:unit_interval, []},
      station_capacity_fraction: {:unit_interval, []},
      capacity_pack_capacity_fraction: {:unit_interval, []},
      command_window_id:
        {:identifier,
         [
           aliases: [:command_window_ref],
           nested: {:command_window, [:id, :window_id, :command_window_id]}
         ]},
      command_window_type:
        {:identifier,
         [
           aliases: [:window_type, :command_window_kind],
           nested: {:command_window, [:type, :window_type, :command_window_type]}
         ]},
      command_window: {:map, []}
    ],
    link: [
      data_volume_mb: {:number, []},
      planned_data_volume_mb:
        {:number, [aliases: [:planned_volume_mb], synonyms: [:planned_volume_mb]]},
      actual_data_volume_mb:
        {:number,
         [
           aliases: [
             :actual_volume_mb,
             :actual_storage_mb,
             :actual_downlink_mb,
             :delivered_data_volume_mb,
             :received_data_volume_mb,
             :delivered_data_mb,
             :received_data_mb
           ],
           synonyms: [:actual_volume_mb, :delivered_data_volume_mb, :received_data_volume_mb]
         ]},
      estimated_data_volume_mb: {:number, []},
      estimated_storage_mb: {:number, []},
      estimated_downlink_mb: {:number, []},
      required_downlink_mb:
        {:number,
         [
           aliases: [
             :target_downlink_mb,
             :downlink_requirement_mb,
             :required_volume_mb,
             :required_data_volume_mb,
             :target_volume_mb,
             :target_data_volume_mb,
             :min_downlink_mb
           ],
           synonyms: [
             :required_volume_mb,
             :required_data_volume_mb,
             :target_downlink_mb,
             :target_volume_mb,
             :target_data_volume_mb
           ]
         ]},
      min_downlink_mb: {:number, []},
      selected_downlink_mb:
        {:number,
         [
           aliases: [:selected_data_volume_mb, :selected_volume_mb],
           synonyms: [:selected_data_volume_mb, :selected_volume_mb]
         ]},
      selected_downlink_shortfall_mb:
        {:number,
         [
           aliases: [:selected_data_volume_shortfall_mb],
           synonyms: [:selected_data_volume_shortfall_mb]
         ]},
      data_volume_shortfall_mb: {:number, []},
      actual_data_volume_shortfall_mb: {:number, []},
      missing_data_volume_mb: {:number, []},
      required_data_volume_gap_mb: {:number, []},
      downlink_requirement_status: {:scalar, []},
      downlink_completion_source: {:scalar, []},
      downlink_completion_sources: {:id_list, [noun: "source ids"]},
      collection_ends_at_s:
        {:number, [aliases: [:collection_end_s, :observation_ends_at_s, :observed_ends_at_s]]},
      planned_delivery_at_s:
        {:number,
         [aliases: [:planned_delivered_at_s, :planned_downlink_at_s, :delivery_due_at_s]]},
      actual_delivery_at_s:
        {:number,
         [
           aliases: [
             :actual_delivered_at_s,
             :delivered_at_s,
             :received_at_s,
             :actual_downlink_at_s
           ]
         ]},
      max_latency_s: {:number, [aliases: [:required_latency_s, :target_latency_s]]},
      planned_latency_s: {:number, []},
      actual_latency_s: {:number, []},
      planned_estimated_throughput_mb: {:number, [aliases: [:estimated_throughput_mb]]},
      actual_throughput_mb:
        {:number,
         [aliases: [:actual_downlink_mb, :delivered_throughput_mb, :received_throughput_mb]]},
      link_protocol: {:scalar, []},
      frequency_band: {:scalar, [aliases: [:rf_band]]},
      modulation: {:scalar, []},
      coding_scheme: {:scalar, []},
      polarization: {:scalar, []},
      data_rate_mbps:
        {:number, [aliases: [:downlink_rate_mbps], synonyms: [:downlink_rate_mbps]]},
      data_rate_mb_s:
        {:number, [aliases: [:downlink_rate_mb_s], synonyms: [:downlink_rate_mb_s]]},
      actual_data_rate_mbps:
        {:number,
         [
           aliases: [:actual_downlink_rate_mbps, :delivered_rate_mbps, :received_rate_mbps],
           synonyms: [:actual_downlink_rate_mbps, :delivered_rate_mbps, :received_rate_mbps]
         ]},
      actual_data_rate_mb_s:
        {:number,
         [
           aliases: [:actual_downlink_rate_mb_s, :delivered_rate_mb_s, :received_rate_mb_s],
           synonyms: [:actual_downlink_rate_mb_s, :delivered_rate_mb_s, :received_rate_mb_s]
         ]},
      actual_duration_s:
        {:number, [aliases: [:actual_contact_duration_s], synonyms: [:actual_contact_duration_s]]},
      contact_duration_s: {:number, []},
      link_margin_db: {:number, [aliases: [:link_margin_d_b]]},
      snr_db: {:number, []},
      eb_no_db: {:number, [aliases: [:ebn0_db, :eb_no_d_b]]},
      bit_error_rate: {:number, [aliases: [:ber]]},
      packet_loss_rate: {:number, []},
      frame_loss_rate: {:number, []},
      carrier_lock: {:boolean, [aliases: [:carrier_locked]]},
      symbol_lock: {:boolean, [aliases: [:symbol_locked]]},
      link_quality_status: {:scalar, [aliases: [:rf_status]]}
    ],
    resource: [
      resource_id: {:identifier, []},
      resource_source_quality: {:scalar, [aliases: [:source_quality]]},
      resource_trust_boundary: {:scalar, [aliases: [:trust_boundary]]},
      resource_trust_boundary_status: {:scalar, [aliases: [:trust_boundary_status]]},
      resource_provenance: {:map, []},
      resource_blocking_dimension: {:scalar, []},
      fuel_margin: {:unit_interval, []},
      power_margin: {:unit_interval, []},
      storage_margin: {:unit_interval, [aliases: [:storage_capacity_margin]]},
      downlink_margin: {:unit_interval, [aliases: [:downlink_capacity_margin]]},
      battery_capacity_wh: {:number, []},
      battery_energy_used_wh: {:number, []},
      battery_energy_generated_wh:
        {:non_neg_number,
         [
           aliases: [
             :energy_generated_wh,
             :estimated_energy_generated_wh,
             :estimated_battery_energy_generated_wh,
             :planned_energy_generated_wh
           ]
         ]},
      battery_state_of_charge: {:unit_interval, [aliases: [:battery_soc]]},
      spacecraft_available: {:boolean, [aliases: [:spacecraft_available?]]},
      payload_available: {:boolean, [aliases: [:payload_available?]]},
      antenna_available: {:boolean, [aliases: [:antenna_available?]]},
      degraded: {:boolean, [aliases: [:degraded?]]},
      mode: {:scalar, []},
      incompatible_activity_types: {:id_list, [noun: "activity types"]},
      suppressed_activity_types: {:id_list, [noun: "activity types"]}
    ],
    observation: [
      collection_id: {:identifier, [aliases: [:collection]]},
      product_id: {:identifier, [aliases: [:data_product_id]]},
      product_ids: {:id_list, [aliases: [:data_product_ids], noun: "product ids"]},
      payload_id: {:identifier, [aliases: [:payload]]},
      instrument_id: {:identifier, [aliases: [:instrument]]},
      target_priority: {:number, [aliases: [:priority]]},
      target_priority_source: {:scalar, []},
      target_priority_objective_ids: {:id_list, [noun: "objective ids"]},
      target_priority_objective_type: {:scalar, []},
      observation_objective_count: {:non_neg_integer, []},
      observation_objective_ids: {:id_list, [noun: "objective ids"]},
      observation_objective_source: {:scalar, []},
      observation_objective_types: {:scalar_list, [noun: "objective types"]},
      contact_success: {:boolean, []},
      contact_result: {:scalar, []},
      contact_success_factor: {:unit_interval, []},
      contact_success_factor_source: {:scalar, []},
      command_success: {:boolean, []},
      command_result: {:scalar, []},
      command_success_factor: {:unit_interval, []},
      command_success_factor_source: {:scalar, []},
      observation_success: {:boolean, []},
      observation_result: {:scalar, []},
      observation_success_factor: {:unit_interval, []},
      observation_success_factor_source: {:scalar, []},
      image_quality_score: {:number, [aliases: [:product_quality_score, :quality_score]]},
      image_quality_status: {:scalar, [aliases: [:product_quality_status, :quality_status]]},
      image_quality_source: {:scalar, [aliases: [:product_quality_source, :quality_source]]},
      cloud_cover_fraction: {:unit_interval, [aliases: [:cloud_fraction, :cloud_cover]]},
      blur_score: {:unit_interval, [aliases: [:image_blur_score, :sharpness_loss_fraction]]},
      maneuver_success: {:boolean, []},
      maneuver_result: {:scalar, []},
      maneuver_success_factor: {:unit_interval, []},
      maneuver_success_factor_source: {:scalar, []},
      feedback_weight: {:number, []},
      feedback_weight_source: {:scalar, []},
      collection_latency_objective_count: {:non_neg_integer, []},
      collection_latency_objective_ids: {:id_list, [noun: "objective ids"]},
      collection_latency_objective_source: {:scalar, []},
      collection_latency_objective_types: {:scalar_list, [noun: "objective types"]}
    ],
    thermal_pointing: [
      pointing_mode: {:scalar, [aliases: [:attitude_mode], synonyms: [:attitude_mode]]},
      pointing_target_id:
        {:identifier, [aliases: [:attitude_target_id], synonyms: [:attitude_target_id]]},
      boresight_axis: {:scalar, [aliases: [:sensor_axis]]},
      off_nadir_angle_deg: {:number, [aliases: [:look_angle_deg]]},
      slew_angle_deg: {:number, []},
      slew_rate_deg_s: {:number, []},
      pointing_error_deg:
        {:number, [aliases: [:attitude_error_deg], synonyms: [:attitude_error_deg]]},
      pointing_status: {:scalar, [aliases: [:attitude_status], synonyms: [:attitude_status]]},
      pointing_model: {:scalar, [aliases: [:attitude_model], synonyms: [:attitude_model]]},
      pointing_source: {:scalar, [aliases: [:attitude_source], synonyms: [:attitude_source]]},
      pointing_confidence:
        {:number, [aliases: [:attitude_confidence], synonyms: [:attitude_confidence]]},
      roll_deg: {:number, []},
      pitch_deg: {:number, []},
      yaw_deg: {:number, []},
      thermal_zone_id: {:identifier, [aliases: [:thermal_component_id, :thermal_node_id]]},
      temperature_c: {:number, [aliases: [:temp_c]]},
      planned_temperature_c:
        {:number,
         [aliases: [:planned_temp_c, :predicted_temperature_c, :estimated_temperature_c]]},
      actual_temperature_c:
        {:number, [aliases: [:actual_temp_c, :measured_temperature_c, :measured_temp_c]]},
      min_operating_temperature_c:
        {:number, [aliases: [:minimum_operating_temperature_c, :min_temperature_c]]},
      max_operating_temperature_c:
        {:number, [aliases: [:maximum_operating_temperature_c, :max_temperature_c]]},
      thermal_margin_c: {:number, [aliases: [:temperature_margin_c]]},
      thermal_status: {:scalar, [aliases: [:temperature_status]]},
      thermal_model: {:scalar, [aliases: [:temperature_model]]},
      thermal_source: {:scalar, [aliases: [:temperature_source]]},
      thermal_confidence: {:number, [aliases: [:temperature_confidence]]},
      eclipse_overlap_fraction: {:number, [aliases: [:eclipse_fraction, :eclipsed_fraction]]},
      eclipse_overlap_s: {:number, [aliases: [:eclipse_overlap_seconds]]},
      lighting_condition: {:scalar, [aliases: [:lighting_status]]},
      lighting_condition_detail: {:scalar, [aliases: [:lighting_detail]]},
      lighting_condition_model: {:scalar, [aliases: [:lighting_model]]},
      lighting_detail_model: {:scalar, [aliases: [:lighting_detail_source]]},
      lighting_confidence: {:number_or_scalar, [aliases: [:lighting_confidence_label]]}
    ]
  ]

  @list_kinds [:id_list, :scalar_list, :map_list, :non_neg_number_list]

  @doc "The full field table, `[facet: [name: {kind, options}]]`."
  def table, do: @table

  @doc "Struct defaults of a facet (`[]` for list kinds, `nil` otherwise)."
  def defaults(facet) do
    for {name, {kind, _opts}} <- Keyword.fetch!(@table, facet), do: {name, default(kind)}
  end

  @doc false
  def default(kind) when kind in @list_kinds, do: []
  def default(_kind), do: nil
end
