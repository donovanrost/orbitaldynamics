defmodule OrbitalDynamics.Communications.ContactAllocation.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  alias OrbitalDynamics.Communications.ContactAllocation

  field(:id, :stable_id, required: true)
  field(:contact_id, :stable_id, required: true)

  field(:allocation_status, enum({ContactAllocation, :capabilities, [], :row_statuses}),
    required: true
  )

  field(
    :effective_allocation_status,
    enum({ContactAllocation, :capabilities, [], :effective_row_statuses}),
    required: true
  )

  field :actual_data_rate_throughput_derivation, :object do
    field(:actual_data_rate_mb_s, :number)
    field(:actual_data_rate_mbps, :number)
    field(:actual_throughput_mb, :number)
    field(:derivation, :string)
    field(:duration_s, :number)
    field(:rate_unit, :string)
  end

  field(:actual_throughput_mb, :number)
  field(:allocation_reason, :string)
  field(:antenna_available, :boolean)

  field(
    :approval_requirements,
    list_of(nested(OrbitalDynamics.Communications.SpecFragments.ApprovalRequirements))
  )

  field(
    :approval_rule_matches,
    list_of(nested(OrbitalDynamics.Communications.SpecFragments.ApprovalRuleMatches))
  )

  field(
    :approval_status,
    enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])
  )

  field(:battery_capacity_wh, :number)
  field(:battery_energy_generated_wh, :number, min: 0.0)
  field(:battery_energy_used_wh, :number)
  field(:battery_state_of_charge, :number, min: 0.0, max: 1.0)
  field(:candidate_downlink_mb, :number, min: 0.0)
  field(:capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_pack_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:capacity_pack_group_id, :stable_id)
  field(:capacity_pack_status, :string)
  field(:capacity_pack_used_fraction, :number, min: 0.0, max: 1.0)
  field(:command_result, :string)
  field(:command_success, :boolean)
  field(:command_success_factor, :number, min: 0.0, max: 1.0)
  field(:command_success_factor_source, :string)
  field(:completed_fraction, :number, min: 0.0, max: 1.0)
  field(:contact_result, :string)
  field(:contact_status, :string)
  field(:contact_success, :boolean)
  field(:contact_success_factor, :number, min: 0.0, max: 1.0)
  field(:contact_success_factor_source, :string)
  field(:contention_group_id, :stable_id)
  field(:deferred_contact_ids, list_of(:stable_id))

  field :deferred_contact_priorities, list_of(:object) do
    field(:contact_id, :stable_id)
    field(:priority, :number)
    field(:priority_source, :string)
  end

  field(:degraded, :boolean)
  field(:direction, :string)
  field(:downlink_completion_ratio, :number, min: 0.0, max: 1.0)
  field(:downlink_completion_source, :string)
  field(:downlink_completion_sources, list_of(:string))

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
  field(:downlink_margin, :number)
  field(:downlink_requirement_status, :string)
  field(:ends_at_s, :number)
  field(:fuel_margin, :number)
  field(:ground_station_id, :stable_id)
  field(:ignored_priority_override_contact_ids, list_of(:stable_id))
  field(:ignored_priority_override_count, :integer, min: 0)
  field(:ignored_priority_override_input, :string)
  field(:ignored_priority_override_keys, list_of(:string))
  field(:incompatible_activity_types, list_of(:string))
  field(:mode, :string)
  field(:payload_available, :boolean)

  field(
    :policy_decision,
    nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision)
  )

  field(:power_margin, :number)
  field(:priority_field_evidence_counts, map_of(integer(min: 0)))
  field(:priority_fields_without_numeric_evidence, list_of(:string))
  field(:priority_fields_without_numeric_evidence_count, :integer, min: 0)
  field(:provenance, :map, schema: %{"additionalProperties" => true})
  field(:provider_counteroffer_cost_delta, :number)
  field(:provider_counteroffer_duration_delta_s, :number)
  field(:provider_counteroffer_end_delta_s, :number)
  field(:provider_counteroffer_ends_at_s, :number)
  field(:provider_counteroffer_id, :stable_id)
  field(:provider_counteroffer_lock_deadline_s, :number)

  field(
    :provider_counteroffer_negotiation_state,
    enum(["proposed", "pending", "accepted", "rejected", "expired", "canceled", "unknown"])
  )

  field(:provider_counteroffer_reason_code, :string)
  field(:provider_counteroffer_start_delta_s, :number)
  field(:provider_counteroffer_starts_at_s, :number)
  field(:provider_counteroffer_status, :string)
  field(:requested_priority_fields, list_of(:string))
  field(:required_capacity_fraction, :number, min: 0.0, max: 1.0)
  field(:required_capacity_fraction_source, :string)
  field(:required_downlink_mb, :number, min: 0.0)
  field(:resolution_priority_override_contact_ids, list_of(:stable_id))
  field(:resolution_priority_override_count, :integer, min: 0)
  field(:resource_blocking_dimension, :string)
  field(:resource_provenance, :map)
  field(:resource_source_quality, :string)
  field(:resource_trust_boundary, :string)
  field(:resource_trust_boundary_status, :string)
  field(:review_status, :string)
  field(:scenario_id, :stable_id)
  field(:selected, :boolean)
  field(:selected_contact_id, :stable_id)
  field(:selected_downlink_shortfall_mb, :number, min: 0.0)
  field(:selected_priority, :number)
  field(:selected_priority_source, :string)
  field(:source_approval_status, :string)
  field(:source_contact_suppression, :map)

  field(
    :source_contention_recommendation,
    nested(
      OrbitalDynamics.Communications.ContactAllocation.ReportSpec.SourceContentionRecommendation
    )
  )

  field(:source_resource_summary, :map)
  field(:source_resource_suppression, :map)
  field(:source_station_calendar_contact, :map)
  field(:source_station_calendar_entry, :map)
  field(:source_station_calendar_overlaps, :list)
  field(:source_window_id, :stable_id)
  field(:source_window_revision, :string, min: 1)
  field(:spacecraft_available, :boolean)
  field(:spacecraft_id, :stable_id)
  field(:starts_at_s, :number)
  field(:station_availability, :string)
  field(:station_calendar_ambiguous_entry_count, :integer, min: 0)
  field(:station_calendar_ambiguous_entry_ids, list_of(:stable_id))
  field(:station_calendar_directions, list_of(:string))
  field(:station_calendar_entry_ambiguous, :boolean)
  field(:station_calendar_entry_id, :stable_id)
  field(:station_calendar_overlap_availabilities, list_of(:string))
  field(:station_calendar_overlap_count, :integer, min: 0)
  field(:station_calendar_overlap_entry_ids, list_of(:stable_id))
  field(:station_calendar_precedence_availability, :string)
  field(:station_calendar_precedence_rank, :integer, min: 0)
  field(:station_calendar_provider_entry_id, :stable_id)
  field(:station_calendar_provider_id, :stable_id)
  field(:station_calendar_reservation_expires_at_s, list_of(:number))
  field(:station_calendar_reservation_ids, list_of(:stable_id))
  field(:station_calendar_reservation_overlap_count, :integer, min: 0)
  field(:station_calendar_reservation_statuses, list_of(:string))
  field(:station_calendar_reserved_by, list_of(:string))
  field(:station_calendar_status, :string)
  field(:station_calendar_trust_boundary_status, :string)
  field(:station_contention_status, :string)
  field(:station_reservation_expires_at_s, :number)
  field(:station_reservation_id, :stable_id)
  field(:station_reservation_match_status, :string)
  field(:station_reservation_status, :string)
  field(:station_reserved_by, :string)
  field(:storage_margin, :number)
  field(:suppressed_activity_types, list_of(:string))
  field(:suppressed_reason, :string)
  field(:thermal_margin_c, :number)
  field(:trust_boundary, :string)
  field(:type, :string)
end
