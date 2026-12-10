defmodule Orbital.Link.DownlinkLinkBudget.Spec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "downlink_link_budget.v1",
    family: "downlink_link_budget",
    closed: true,
    version: 1,
    schema_keywords: {__MODULE__, :limits_schema, []},
    nested_contracts: []

  alias Orbital.Link.DownlinkLinkBudget

  @legacy_rf ~w(occupied_bandwidth coding_efficiency modulation_efficiency)
  @mode_rf ~w(allocated_bandwidth transmission)
  @mode_terms ~w(mode_id evaluated_symbol_rate_sps occupied_bandwidth_hz received_es_n0_db effective_es_n0_db required_es_n0_db closure_c_n0_db_hz implementation_loss_db modulation_loss_db)

  schema_contract_field()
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

    field :allocated_bandwidth, :object, closed: true do
      field(:value, :number, required: true, min: 1, max: 1_000_000_000)
      field(:unit, :string, required: true, const: "Hz")
    end

    field :transmission, :object, closed: true do
      field(:id, :stable_id, required: true)
      field(:source, :string, required: true, min: 1)
      field(:net_bits_per_symbol, :number, required: true, schema: %{"exclusiveMinimum" => 0})
      field(:roll_off, :number, required: true, min: 0, max: 1)
      field(:implementation_loss_db, :number, required: true, min: 0, max: 300)
      field(:modulation_loss_db, :number, required: true, min: 0, max: 300)

      field(:symbol_rates_sps, list_of(:number),
        required: true,
        min: 1,
        schema: %{
          "uniqueItems" => true,
          "items" => %{"type" => "number", "exclusiveMinimum" => 0}
        }
      )

      field :threshold, :object,
        required: true,
        closed: true,
        schema: %{
          "if" => %{"properties" => %{"basis" => %{"const" => "eb_n0"}}},
          "then" => %{"required" => ["reference_bits_per_symbol"]},
          "else" => %{"not" => %{"required" => ["reference_bits_per_symbol"]}}
        } do
        field(:basis, enum(["es_n0", "eb_n0"]), required: true)
        field(:value_db, :number, required: true, min: -300, max: 300)
        field(:reference_bits_per_symbol, :number, schema: %{"exclusiveMinimum" => 0})

        field :target, :object, required: true, closed: true do
          field(:metric, enum(["ber", "fer", "per"]), required: true)

          field(:probability, :number,
            required: true,
            schema: %{"exclusiveMinimum" => 0, "exclusiveMaximum" => 1}
          )
        end
      end
    end

    field :occupied_bandwidth, :object, closed: true do
      field(:value, :number, required: true, min: 1.0, max: 1_000_000_000.0)

      field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
        required: true,
        const: "Hz"
      )
    end

    field :atmosphere, :object, closed: true do
      field(:frequency_ghz, :number, required: true, min: 0)
      field(:elevation_deg, :number, required: true, min: 0)
      field(:exceedance_percent, :number, required: true, min: 0)
      field(:oxygen_db, :number, required: true, min: 0)
      field(:vapour_db, :number, required: true, min: 0)
      field(:cloud_db, :number, required: true, min: 0)
      field(:gas_db, :number, required: true, min: 0)
      field(:absorbing_db, :number, required: true, min: 0)
      field(:total_db, :number, required: true, min: 0)
      field(:tmr_k, :number, required: true, min: 0)
      field(:sky_temperature_k, :number, required: true, min: 0)
      field(:other_losses_db, :number, required: true, min: 0)
      field(:rain_db, :number, min: 0)
      field(:scintillation_db, :number, min: 0)
      field(:noise_excluding_sky_k, :number, min: 0)
      field(:sky_coupling, :number, min: 0)
      field(:site_ref, :string, required: true)
      field(:coefficients_ref, :string, required: true)
      field(:gas_route, enum(~w(at_probability attenuation_at_mean_conditions)), required: true)
      field(:rain_branch, enum(~w(rain clear_air)), required: true)
      field(:scintillation_status, enum(~w(modelled omitted_below_model_range)), required: true)
      field(:tmr_source, enum(~w(default_275_k surface_temperature)), required: true)

      field(:noise_mode, enum(~w(caller_supplied_system_temperature coupled_sky_brightness)),
        required: true
      )

      field(:editions, list_of(:string),
        required: true,
        const: {:source, {Orbital.Link.Atmosphere, :editions, []}}
      )
    end

    field :explicit_losses, :object, required: true, closed: true do
      field(:value, :number, required: true, min: 0.0, max: 300.0)

      field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
        required: true,
        const: "dB"
      )
    end

    field :coding_efficiency, :object, closed: true do
      field(:value, :number, required: true, min: 0.01, max: 1.0)

      field(:unit, enum(["km", "deg", "s", "Hz", "W", "dBi", "K", "dB", "ratio", "bit/s/Hz"]),
        required: true,
        const: "ratio"
      )
    end

    field :modulation_efficiency, :object, closed: true do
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

    field :required_eb_n0, :object, closed: true do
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
    field(:mode_id, :stable_id)
    field(:evaluated_symbol_rate_sps, :number)
    field(:occupied_bandwidth_hz, :number)
    field(:received_es_n0_db, :number)
    field(:effective_es_n0_db, :number)
    field(:required_es_n0_db, :number)
    field(:closure_c_n0_db_hz, :number)
    field(:implementation_loss_db, :number)
    field(:modulation_loss_db, :number)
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

  field(:assumptions, :map, required: true)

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

  field(:model_limits, list_of(:string), required: true)

  @doc false
  def limits_schema do
    mode = %{"properties" => %{"rf_link" => %{"required" => ["transmission"]}}}
    branch = %{"if" => mode, "then" => rate_branch(true), "else" => rate_branch(false)}

    limits =
      for noise_mode <- ~w(caller_supplied_system_temperature coupled_sky_brightness),
          status <- ~w(modelled omitted_below_model_range) do
        evidence = %{"noise_mode" => noise_mode, "scintillation_status" => status}

        condition = %{
          "required" => ["rf_link"],
          "properties" => %{
            "rf_link" => %{
              "required" => ["atmosphere"],
              "properties" => %{
                "atmosphere" => %{
                  "properties" => Map.new(evidence, fn {k, v} -> {k, %{"const" => v}} end)
                }
              }
            }
          }
        }

        %{"if" => condition, "then" => limits_for(mode, %{"atmosphere" => evidence})}
      end

    clear = %{
      "if" => %{"properties" => %{"rf_link" => %{"not" => %{"required" => ["atmosphere"]}}}},
      "then" => limits_for(mode, %{})
    }

    %{"allOf" => [branch, clear | limits]}
  end

  defp limits_for(mode, rf) do
    constraint = fn rf ->
      %{"properties" => %{"model_limits" => %{"const" => DownlinkLinkBudget.limits(rf)}}}
    end

    %{
      "if" => mode,
      "then" => constraint.(Map.put(rf, "transmission", %{})),
      "else" => constraint.(rf)
    }
  end

  defp rate_branch(transmission?) do
    {rf, required, forbidden, policy, terms} =
      if transmission?,
        do:
          {%{"transmission" => %{}}, @mode_rf, @legacy_rf, exclude(["required_eb_n0"]),
           %{"required" => @mode_terms}},
        else:
          {%{}, @legacy_rf, @mode_rf, %{"required" => ["required_eb_n0"]}, exclude(@mode_terms)}

    %{
      "properties" => %{
        "rf_link" => Map.put(exclude(forbidden), "required", required),
        "margin_policy" => policy,
        "derived" => terms,
        "assumptions" => %{"const" => DownlinkLinkBudget.assumptions(rf)}
      }
    }
  end

  defp exclude(fields), do: %{"not" => %{"anyOf" => Enum.map(fields, &%{"required" => [&1]})}}

  # The producer's replay: the derived values must be reproducible from the declared inputs.
  def semantic_checks(artifact, path) do
    case DownlinkLinkBudget.validate_artifact(artifact) do
      :ok -> []
      {:error, reason} -> [issue(path, reason)]
    end
  end
end
