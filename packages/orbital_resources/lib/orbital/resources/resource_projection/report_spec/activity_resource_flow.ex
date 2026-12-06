defmodule Orbital.Resources.ResourceProjection.ReportSpec.ActivityResourceFlow do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:activity_id, :stable_id)
  field(:activity_type, :string)
  field(:actual_data_volume_mb, :number, min: 0.0)
  field(:actual_delivery_at_s, :number)
  field(:actual_latency_s, :number, min: 0.0)
  field(:battery_energy_consumed_wh, :number, min: 0.0)
  field(:battery_energy_delta_wh, :number)
  field(:battery_energy_generated_wh, :number, min: 0.0)
  field(:battery_energy_used_after_wh, :number, min: 0.0)
  field(:battery_energy_used_before_wh, :number, min: 0.0)
  field(:battery_overuse_wh, :number, min: 0.0)
  field(:battery_state_of_charge_after, :number, min: 0.0, max: 1.0)
  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:collection_ends_at_s, :number)
  field(:completed_fraction, :number, min: 0.0, max: 1.0)
  field(:contact_mode, :string)
  field(:data_volume_completion_fraction, :number, min: 0.0)
  field(:data_volume_delta_mb, :number)
  field(:direction, :string)

  field :downlink_link_budget, :object, closed: true do
    field(:schema_contract, :string, required: true, const: "downlink_link_budget.v1")
    field(:id, :stable_id, required: true)
    field(:model, :string, required: true, const: "deterministic_point_one_way_downlink_budget")

    field(:status, enum(["supported", "below_minimum_elevation", "insufficient_link_margin"]),
      required: true
    )

    field(:pass, :boolean, required: true)

    field :contact_binding, :object, required: true, closed: true do
      field(:contact_id, :stable_id, required: true)
      field(:spacecraft_id, :stable_id, required: true)
      field(:ground_station_id, :stable_id, required: true)
      field(:direction, :string, required: true, const: "downlink")
      field(:mode, :string, required: true, const: "fixed_single_carrier")
      field(:starts_at_s, :number, required: true, min: 0.0, max: 1_000_000_000_000.0)
      field(:ends_at_s, :number, required: true, min: 0.0, max: 1_000_000_000_000.0)

      field(:duration_s, :number,
        required: true,
        max: 1_000_000_000_000.0,
        schema: %{"exclusiveMinimum" => 0.0}
      )

      field(:source_window_id, :stable_id, required: true)
      field(:source_window_revision, :string, required: true, min: 1)
    end

    field :access_window, :object, required: true, closed: true do
      field(:id, :stable_id, required: true)
      field(:revision, :string, required: true, min: 1)
      field(:spacecraft_id, :stable_id, required: true)
      field(:ground_station_id, :stable_id, required: true)
      field(:starts_at_s, :number, required: true, min: 0.0, max: 1_000_000_000_000.0)
      field(:ends_at_s, :number, required: true, min: 0.0, max: 1_000_000_000_000.0)
      field(:source, :string, required: true, min: 1)
      field(:source_revision, :string, required: true, min: 1)
    end

    field :geometry, :object, required: true, closed: true do
      field :slant_range, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 100.0, max: 6000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "km"
        )
      end

      field :elevation, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 90.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "deg"
        )
      end

      field :sample_at, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 1_000_000_000_000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "s"
        )
      end
    end

    field :spacecraft_terminal, :object, required: true, closed: true do
      field(:id, :stable_id, required: true)
      field(:spacecraft_id, :stable_id, required: true)
      field(:source, :string, required: true, min: 1)
      field(:revision, :string, required: true, min: 1)
      field(:direction, :string, required: true, const: "downlink")
      field(:mode, :string, required: true, const: "fixed_single_carrier")

      field :carrier_frequency, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 100_000_000.0, max: 100_000_000_000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "Hz"
        )
      end

      field :transmit_power, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.001, max: 10000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "W"
        )
      end

      field :transmit_antenna_gain, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 100.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "dBi"
        )
      end
    end

    field :ground_terminal, :object, required: true, closed: true do
      field(:id, :stable_id, required: true)
      field(:ground_station_id, :stable_id, required: true)
      field(:source, :string, required: true, min: 1)
      field(:revision, :string, required: true, min: 1)
      field(:direction, :string, required: true, const: "downlink")
      field(:mode, :string, required: true, const: "fixed_single_carrier")

      field :carrier_frequency, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 100_000_000.0, max: 100_000_000_000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "Hz"
        )
      end

      field :receive_antenna_gain, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 100.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "dBi"
        )
      end

      field :system_noise_temperature, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 1.0, max: 10000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "K"
        )
      end
    end

    field :rf_link, :object, required: true, closed: true do
      field(:direction, :string, required: true, const: "downlink")
      field(:mode, :string, required: true, const: "fixed_single_carrier")

      field :carrier_frequency, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 100_000_000.0, max: 100_000_000_000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "Hz"
        )
      end

      field :occupied_bandwidth, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 1.0, max: 1_000_000_000.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "Hz"
        )
      end

      field :explicit_losses, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 300.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "dB"
        )
      end

      field :coding_efficiency, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.01, max: 1.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "ratio"
        )
      end

      field :modulation_efficiency, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.01, max: 16.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "bit/s/Hz"
        )
      end
    end

    field :margin_policy, :object, required: true, closed: true do
      field :minimum_elevation, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 90.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "deg"
        )
      end

      field :required_eb_n0, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 100.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "dB"
        )
      end

      field :required_margin, :object, required: true, closed: true do
        field(:value, :number, required: true, min: 0.0, max: 100.0)

        field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
          required: true,
          const: "dB"
        )
      end
    end

    field :derived, :object, required: true, closed: true do
      field(:transmit_power_dbw, :number, required: true)
      field(:eirp_dbw, :number, required: true)
      field(:free_space_path_loss_db, :number, required: true, min: 0.0)
      field(:received_power_dbw, :number, required: true)
      field(:noise_spectral_density_dbw_per_hz, :number, required: true)
      field(:c_n0_db_hz, :number, required: true)
      field(:configured_data_rate_bps, :number, required: true, min: 0.0)
      field(:configured_data_rate_mbps, :number, required: true, min: 0.0)
      field(:eb_n0_db, :number, required: true)
      field(:eb_n0_margin_db, :number, required: true)
      field(:required_margin_db, :number, required: true, min: 0.0)
      field(:pass_fail_margin_db, :number, required: true)
      field(:geometry_margin_deg, :number, required: true)
      field(:supported_data_rate_bps, :number, required: true, min: 0.0)
      field(:supported_data_rate_mbps, :number, required: true, min: 0.0)
      field(:supported_volume_mb, :number, required: true, min: 0.0)
    end

    field(:assumptions, :map,
      required: true,
      const: %{
        "boltzmann_constant_w_hz_k" => 1.380649e-23,
        "calibration" => "none",
        "configured_data_rate_model" =>
          "occupied_bandwidth_hz_times_coding_efficiency_times_modulation_efficiency_bits_per_hz",
        "free_space_path_loss_model" => "20_log10_4_pi_range_m_frequency_hz_over_c",
        "input_envelope_basis" =>
          "bounded_leo_ground_downlink_engineering_screen_not_mission_certification",
        "input_envelopes" => %{
          "antenna_gain_dbi" => %{"maximum" => 100.0, "minimum" => 0.0},
          "carrier_frequency_hz" => %{"maximum" => 100_000_000_000.0, "minimum" => 100_000_000.0},
          "coding_efficiency_ratio" => %{"maximum" => 1.0, "minimum" => 0.01},
          "elevation_deg" => %{"maximum" => 90.0, "minimum" => 0.0},
          "explicit_losses_db" => %{"maximum" => 300.0, "minimum" => 0.0},
          "modulation_efficiency_bit_s_hz" => %{"maximum" => 16.0, "minimum" => 0.01},
          "occupied_bandwidth_hz" => %{"maximum" => 1_000_000_000.0, "minimum" => 1.0},
          "required_eb_n0_db" => %{"maximum" => 100.0, "minimum" => 0.0},
          "required_margin_db" => %{"maximum" => 100.0, "minimum" => 0.0},
          "slant_range_km" => %{"maximum" => 6000.0, "minimum" => 100.0},
          "system_noise_temperature_k" => %{"maximum" => 10000.0, "minimum" => 1.0},
          "time_s" => %{"maximum" => 1_000_000_000_000.0, "minimum" => 0.0},
          "transmit_power_w" => %{"maximum" => 10000.0, "minimum" => 0.001}
        },
        "megabyte_definition_bits" => 8_000_000.0,
        "noise_density_model" => "10_log10_boltzmann_constant_times_system_noise_temperature_k",
        "pass_threshold" =>
          "elevation_at_or_above_minimum_and_eb_n0_minus_required_eb_n0_minus_required_margin_at_or_above_zero",
        "speed_of_light_m_s" => 299_792_458.0,
        "supported_rate_model" =>
          "configured_fixed_mode_rate_when_geometry_and_margin_pass_else_zero",
        "supported_volume_model" =>
          "supported_data_rate_bps_times_contact_duration_s_over_8000000"
      },
      schema: %{"additionalProperties" => true}
    )

    field :provenance, :object, required: true, closed: true do
      field(:source, :string, required: true, min: 1)
      field(:source_revision, :string, required: true, min: 1)
      field(:access_window_source, :string, required: true, min: 1)
      field(:access_window_source_revision, :string, required: true, min: 1)
      field(:spacecraft_terminal_source, :string, required: true, min: 1)
      field(:spacecraft_terminal_revision, :string, required: true, min: 1)
      field(:ground_terminal_source, :string, required: true, min: 1)
      field(:ground_terminal_revision, :string, required: true, min: 1)
      field(:builder, :string, required: true, min: 1)
    end

    field(
      :model_limits,
      list_of(
        enum([
          "explicit_losses_only",
          "no_adaptive_coding_or_modulation",
          "no_antenna_pattern_integration",
          "no_atmospheric_rain_or_polarization_integration",
          "no_hidden_calibration",
          "no_provider_reservation_or_network_truth",
          "no_schedule_mutation",
          "one_way_downlink_only",
          "single_fixed_mode_only",
          "supplied_point_geometry_not_recomputed"
        ])
      ),
      required: true,
      const: [
        "explicit_losses_only",
        "no_adaptive_coding_or_modulation",
        "no_antenna_pattern_integration",
        "no_atmospheric_rain_or_polarization_integration",
        "no_hidden_calibration",
        "no_provider_reservation_or_network_truth",
        "no_schedule_mutation",
        "one_way_downlink_only",
        "single_fixed_mode_only",
        "supplied_point_geometry_not_recomputed"
      ]
    )
  end

  field(:downlink_link_budget_id, :stable_id)
  field(:downlink_margin_after, :number)
  field(:downlink_shortfall_mb, :number, min: 0.0)
  field(:downlink_used_after_mb, :number, min: 0.0)
  field(:downlink_used_before_mb, :number, min: 0.0)
  field(:downlinked_mb, :number, min: 0.0)
  field(:ends_at_s, :number)
  field(:ground_station_id, :stable_id)
  field(:incompatible_activity_types, list_of(:string))
  field(:latency_basis, enum(["planned", "actual"]))
  field(:latency_margin_s, :number)
  field(:latency_status, enum(["within_limit", "late"]))
  field(:max_latency_s, :number, min: 0.0)
  field(:mode, :string)
  field(:planned_data_volume_mb, :number, min: 0.0)
  field(:planned_delivery_at_s, :number)
  field(:planned_downlink_mb, :number, min: 0.0)
  field(:planned_latency_s, :number, min: 0.0)
  field(:resource_effect_reason, :string)
  field(:resource_effect_status, enum(["projected", "ignored"]))
  field(:source_window, nested(Orbital.Resources.ResourceProjection.ReportSpec.SourceWindow))
  field(:source_window_id, :stable_id)
  field(:source_window_revision, :string, min: 1)
  field(:source_window_type, :string)
  field(:starts_at_s, :number)
  field(:station_calendar_directions, list_of(:string))
  field(:station_calendar_entry_id, :stable_id)
  field(:station_calendar_provider_entry_id, :stable_id)
  field(:station_calendar_provider_id, :stable_id)
  field(:storage_available_before_downlink_mb, :number, min: 0.0)
  field(:storage_delta_mb, :number)
  field(:storage_margin_after, :number)
  field(:storage_overflow_mb, :number, min: 0.0)
  field(:storage_produced_mb, :number, min: 0.0)
  field(:storage_used_after_mb, :number, min: 0.0)
  field(:storage_used_before_mb, :number, min: 0.0)
  field(:suppressed_activity_types, list_of(:string))
  field(:unused_downlink_capacity_mb, :number, min: 0.0)
end
