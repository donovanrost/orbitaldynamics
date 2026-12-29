defmodule Orbital.Link.PassExample do
  @moduledoc false
  alias Orbital.Link.Antenna

  def contact do
    %{
      "id" => "dl_1",
      "type" => "downlink",
      "spacecraft_id" => "sc_1",
      "ground_station_id" => "gs_1",
      "direction" => "downlink",
      "mode" => "fixed_single_carrier",
      "starts_at_s" => 0.0,
      "ends_at_s" => 600.0,
      "source_window_id" => "access",
      "source_window_revision" => "r1"
    }
  end

  def declaration do
    terminal = %{source: "synthetic reference", pattern: Antenna.isotropic(0), polarization: 1}

    %{
      spacecraft: Map.merge(terminal, %{id: "tx", spacecraft_id: "sc_1"}),
      ground: Map.merge(terminal, %{id: "rx", ground_station_id: "gs_1"}),
      frequency_hz: 2.2e9,
      transmit_power_w: 10,
      line_loss_db: 1,
      noise: {:fixed, 250},
      allocated_bandwidth_hz: 5.0e6,
      mode: %{
        "id" => "test-mode",
        "source" => "synthetic reference",
        "net_bits_per_symbol" => 1,
        "roll_off" => 0.25,
        "threshold" => %{
          "basis" => "es_n0",
          "value_db" => 2,
          "target" => %{"metric" => "per", "probability" => 0.001}
        },
        "implementation_loss_db" => 0,
        "modulation_loss_db" => 0,
        "symbol_rates_sps" => [2.0e5, 1.0e6, 4.0e6]
      }
    }
  end

  def atmospheric_profile do
    alias Orbital.Link.Atmosphere
    alias Atmosphere.{Site, Coefficients}
    grid = Enum.map(2..700, &(&1 / 2))
    rows = fn fs -> Enum.map_join(fs, "\n", &"#{&1} 0.01 0 0 0") end

    {:ok, tables} =
      Coefficients.parse(rows.(Enum.sort([118.75 | grid])), rows.(grid), "synthetic")

    site_file = Application.app_dir(:orbital_link, "priv/examples/atmosphere/synthetic_site.json")
    {:ok, site} = Site.parse(File.read!(site_file))

    link = %{
      frequency_ghz: 8.2,
      polarization: :circular,
      antenna_diameter_m: 1,
      antenna_efficiency: 0.65
    }

    {:ok, profile} = Atmosphere.prepare(site, link, 1, tables)
    profile
  end

  def policy,
    do: %{
      "required_margin_db" => 1,
      "acquisition_s" => 2,
      "acquisition_source" => "synthetic reference",
      "minimum_elevation_deg" => 5
    }

  def controls, do: %{"max_step_s" => 10, "time_tolerance_s" => 0.001}
  def source, do: %{"state" => "circular-r1", "station" => "equator-r1", "attitude" => "nadir-r1"}

  def geometry(range, el) do
    axes = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}

    %{
      range_km: range,
      elevation_deg: el,
      los: {0, 0, 1},
      spacecraft_axes: axes,
      ground_axes: axes
    }
  end

  # Independent rectangle rule for the reference 600-second contacts.
  def dense_capacity(prepared, geometry, step) do
    samples =
      for i <- 0..(round(600 / step) - 1) do
        Orbital.Link.PassCapacity.sample(prepared, geometry.((i + 0.5) * step))
      end

    Enum.map(0..(tuple_size(prepared.frontier.rows) - 1), fn index ->
      row = Orbital.Link.Transmission.row(prepared.frontier, index)

      duration =
        samples
        |> Enum.map(fn
          {:ok, cn0} -> cn0 >= row.closure_c_n0_db_hz
          _ -> false
        end)
        |> Enum.chunk_by(& &1)
        |> Enum.filter(&hd/1)
        |> Enum.map(&max(length(&1) * step - prepared.policy["acquisition_s"], 0))
        |> Enum.sum()

      {duration * row.information_rate_bps, row.symbol_rate_sps}
    end)
    |> Enum.max_by(&elem(&1, 0))
  end
end
