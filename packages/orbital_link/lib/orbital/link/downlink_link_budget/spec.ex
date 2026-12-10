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

  @assumptions {DownlinkLinkBudget, :assumptions, []}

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

    field :occupied_bandwidth, :object, required: true, closed: true do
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
    const: {:source, @assumptions},
    const_message: "must equal the declared downlink link budget assumptions"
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

  field(:model_limits, list_of(:string), required: true)

  @doc false
  def limits_schema do
    base = DownlinkLinkBudget.model_limits()

    limits =
      for mode <- ~w(caller_supplied_system_temperature coupled_sky_brightness),
          status <- ~w(modelled omitted_below_model_range) do
        evidence = %{"noise_mode" => mode, "scintillation_status" => status}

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

        declared = DownlinkLinkBudget.AtmosphericTerms.limits(base, %{"atmosphere" => evidence})

        %{
          "if" => condition,
          "then" => %{"properties" => %{"model_limits" => %{"const" => declared}}}
        }
      end

    legacy = %{
      "if" => %{"properties" => %{"rf_link" => %{"not" => %{"required" => ["atmosphere"]}}}},
      "then" => %{"properties" => %{"model_limits" => %{"const" => base}}}
    }

    %{"allOf" => [legacy | limits]}
  end

  # The producer's replay: the derived values must be reproducible from the declared inputs.
  def semantic_checks(artifact, path) do
    case DownlinkLinkBudget.validate_artifact(artifact) do
      :ok -> []
      {:error, reason} -> [issue(path, reason)]
    end
  end
end
