defmodule MissionReplay.Service do
  @moduledoc false
  alias Orbital.Link.{Antenna, PassCapacity}
  alias Orbital.DataStorage
  alias Orbital.Resources.ResourceStateTrace

  defp pattern({peak, width, floor}), do: Antenna.gaussian(peak, width, floor)

  def prepare(p) do
    terminal = %{source: "synthetic", polarization: p.polarization}

    radio = %{
      spacecraft:
        Map.merge(terminal, %{
          id: "tx",
          spacecraft_id: "sc",
          pattern: pattern(p.tx_pattern)
        }),
      ground:
        Map.merge(terminal, %{
          id: "rx",
          ground_station_id: "west",
          pattern: pattern(p.rx_pattern)
        }),
      frequency_hz: p.frequency_hz,
      transmit_power_w: p.power_w,
      line_loss_db: p.line_loss_db,
      noise: {:fixed, p.temperature_k},
      allocated_bandwidth_hz: p.bandwidth_hz,
      mode: %{
        id: "mode",
        source: "synthetic",
        net_bits_per_symbol: p.bits_per_symbol,
        roll_off: p.roll_off,
        threshold: %{
          basis: "es_n0",
          value_db: p.es_n0_db,
          target: %{metric: "per", probability: 0.001}
        },
        implementation_loss_db: p.implementation_loss_db,
        modulation_loss_db: p.modulation_loss_db,
        symbol_rates_sps: [p.clock_sps]
      }
    }

    PassCapacity.prepare(%{radio | mode: Orbital.Artifact.Encoding.stringify_keys(radio.mode)}, %{
      "required_margin_db" => p.margin_db,
      "acquisition_s" => p.acquisition_s,
      "acquisition_source" => "synthetic",
      "minimum_elevation_deg" => elem(p.station_deg, 2)
    })
  end

  def run(p, radio, g, i) do
    id = "east-#{i + 1}"
    score = trunc(p.sensor_bps * elem(p.dwell_s, i))

    case MissionReplay.Geometry.pointing(g, p, i) do
      {:refused, leg, why} -> %{id: id, score: score, refusal: {leg, why}}
      {m, geometry} -> solve(p, radio, m, geometry, i, id, score)
    end
  end

  defp solve(p, radio, m, geometry, i, id, score) do
    {rise, set} = m.station

    contact = %{
      "id" => id,
      "type" => "downlink",
      "spacecraft_id" => "sc",
      "ground_station_id" => "west",
      "direction" => "downlink",
      "mode" => "fixed_single_carrier",
      "starts_at_s" => rise,
      "ends_at_s" => set,
      "source_window_id" => "west-#{i + 1}",
      "source_window_revision" => "r1"
    }

    source = %{
      "state" => "j2-r1",
      "station" => "west",
      "attitude" => Orbital.Artifact.Encoding.content_digest(m.second)
    }

    controls = %{"max_step_s" => p.link_step_s, "time_tolerance_s" => p.link_tolerance_s}
    offer = PassCapacity.build(contact, radio, geometry, source, controls)
    :ok = PassCapacity.validate_artifact(offer)
    grant = %{contact | "ends_at_s" => m.stop}
    allocated = PassCapacity.build(grant, radio, geometry, source, controls)

    rows =
      PassCapacity.recorder_rows([
        Map.merge(grant, %{
          "effective_allocation_status" => "allocated",
          "downlink_pass_capacity" => allocated
        })
      ])

    data = storage(p, m, id, allocated, rows)
    trace = energy(p, m, rise)

    Map.merge(m, %{
      id: id,
      offer: offer,
      allocated: allocated,
      data: data,
      trace: trace,
      score: score
    })
  end

  defp storage(p, m, id, allocated, rows) do
    product = %{
      "kind" => "generation",
      "source_id" => id,
      "timing" => "interval",
      "starts_at_s" => m.on,
      "ends_at_s" => m.off,
      "amount" => p.sensor_bps,
      "evidence" => id
    }

    offers =
      for r <- rows,
          do: %{
            "kind" => "offer",
            "contact_id" => id,
            "timing" => "interval",
            "starts_at_s" => r["starts_at_s"],
            "ends_at_s" => r["ends_at_s"],
            "amount" => r["rate_bit_s"],
            "playback_cap" => r["rate_bit_s"],
            "evidence" => r["source"]
          }

    asset = %{
      "starts_at_s" => 0.0,
      "ends_at_s" => p.horizon_s,
      "capacity_bit" => p.capacity_bit,
      "coverage" => "supported",
      "initial_lots" => [%{"volume_bit" => p.backlog_bit, "generated_at_s" => 0.0}],
      "contacts" => [
        %{
          "contact_id" => id,
          "capacity_kind" => "pass_capacity",
          "capacity_id" => allocated["id"]
        }
      ],
      "ledger" => [product | offers]
    }

    DataStorage.budget(%{"sc" => asset})
  end

  defp energy(p, m, rise) do
    times = [
      0.0,
      m.on - m.first["required_s"],
      m.on,
      m.off,
      rise - m.second["required_s"],
      rise,
      m.stop,
      p.horizon_s
    ]

    activities =
      for {[a, b], mode, i} <-
            Enum.zip([Enum.chunk_every(times, 2, 1, :discard), [0, 1, 2, 0, 1, 3, 0], 0..6]) do
        wh = elem(p.net_w, mode) * (b - a) / 3600

        %{
          id: "phase-#{i}",
          type: "mode-#{mode}",
          starts_at_s: a,
          ends_at_s: b,
          resource_effects: %{
            energy_consumed_wh: max(-wh, 0),
            energy_generated_wh: max(wh, 0),
            data_stored_mb: 0,
            data_removed_mb: 0
          }
        }
      end

    initial = %{
      spacecraft_id: "sc",
      battery_capacity_wh: p.battery_wh,
      battery_energy_used_wh: p.battery_wh - p.initial_wh,
      storage_capacity_mb: p.capacity_bit / 8.0e6,
      storage_used_mb: p.backlog_bit / 8.0e6,
      assumptions: %{initial_state: :operator_declared},
      provenance: %{source_quality: :operator_supplied, trust_boundary: :operator_declared}
    }

    ResourceStateTrace.trace(activities, initial,
      provenance: %{resource_state_trace_revision: "energy-r1"}
    )
  end
end
