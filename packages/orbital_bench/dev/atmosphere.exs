# From orbital_bench: mix run dev/atmosphere.exs
defmodule AtmosphereBench do
  alias Orbital.Link.{Atmosphere, DownlinkLinkBudget}
  alias Atmosphere.{Coefficients, Site}

  def run do
    grid = Enum.map(2..700, &(&1 / 2))

    rows = fn frequencies, coefficients ->
      Enum.map_join(frequencies, "\n", &"#{&1} #{coefficients}")
    end

    oxygen = rows.(Enum.sort([118.75 | grid]), "1.0 0.01 0.001 0.0001")
    vapour = rows.(grid, "0.007 0.0001 0.0 0.0")
    load = fn -> Coefficients.parse(oxygen, vapour, "synthetic benchmark") end
    {:ok, tables} = load.()
    file = Application.app_dir(:orbital_link, "priv/examples/atmosphere/synthetic_site.json")
    {:ok, site} = Site.parse(File.read!(file))

    link = %{
      frequency_ghz: 14.25,
      polarization: :circular,
      antenna_diameter_m: 1,
      antenna_efficiency: 0.65
    }

    prepare = fn -> Atmosphere.prepare(site, link, 0.1, tables) end
    {:ok, profile} = prepare.()
    {:ok, sample} = Atmosphere.evaluate(profile, 30)
    angles = for i <- 0..599, do: 5 + 75 * :math.sin(:math.pi() * i / 599)
    {contact, params} = budget_inputs()
    caller = put_in(params, [:rf_link, :atmosphere], Map.put(sample, "other_losses_db", 3))
    caller = update_in(caller.rf_link, &Map.delete(&1, :explicit_losses))

    coupled =
      caller
      |> update_in([:ground_terminal], &Map.delete(&1, :system_noise_temperature))
      |> update_in(
        [:rf_link, :atmosphere],
        &Map.merge(&1, %{"noise_excluding_sky_k" => 150, "sky_coupling" => 0.8})
      )

    IO.puts(
      "Elixir #{System.version()} / OTP #{System.otp_release()}, #{:erlang.system_info(:system_architecture)}"
    )

    measure("parse both tables", 30, 1, load)
    measure("prepare", 10000, 1, prepare)
    measure("evaluate", 200, 600, fn -> Enum.each(angles, &Atmosphere.evaluate(profile, &1)) end)

    for {name, input} <- [
          {"legacy budget", params},
          {"atmospheric budget", caller},
          {"coupled sky budget", coupled}
        ] do
      measure(name, 5000, 1, fn -> DownlinkLinkBudget.build(contact, input) end)
    end
  end

  defp measure(label, runs, samples, fun) do
    fun.()

    batches =
      for _ <- 1..5 do
        {us, :ok} = :timer.tc(fn -> Enum.each(1..runs, fn _ -> fun.() end) end)
        us / (runs * samples)
      end

    IO.puts("#{label}: #{Float.round(Enum.at(Enum.sort(batches), 2), 3)} µs/sample")
  end

  defp budget_inputs do
    q = fn value, unit -> %{value: value, unit: unit} end
    ids = %{spacecraft_id: "sc", ground_station_id: "gs"}
    mode = %{direction: "downlink", mode: "fixed_single_carrier"}

    window =
      Map.merge(ids, %{
        id: "pass",
        revision: "1",
        starts_at_s: 0,
        ends_at_s: 120,
        source: "bench",
        source_revision: "1"
      })

    contact =
      ids
      |> Map.merge(mode)
      |> Map.merge(%{
        id: "contact",
        type: "downlink",
        starts_at_s: 0,
        ends_at_s: 120,
        source_window_id: "pass",
        source_window_revision: "1"
      })

    rf = Map.put(mode, :carrier_frequency, q.(14.25e9, "Hz"))
    terminal = Map.merge(rf, %{source: "bench", revision: "1"})

    params = %{
      source: "bench",
      source_revision: "1",
      access_window: window,
      geometry: %{slant_range: q.(1000, "km"), elevation: q.(30, "deg"), sample_at: q.(60, "s")},
      spacecraft_terminal:
        Map.merge(terminal, %{
          id: "tx",
          spacecraft_id: "sc",
          transmit_power: q.(20, "W"),
          transmit_antenna_gain: q.(5, "dBi")
        }),
      ground_terminal:
        Map.merge(terminal, %{
          id: "rx",
          ground_station_id: "gs",
          receive_antenna_gain: q.(35, "dBi"),
          system_noise_temperature: q.(500, "K")
        }),
      rf_link:
        Map.merge(rf, %{
          occupied_bandwidth: q.(1.0e6, "Hz"),
          explicit_losses: q.(3, "dB"),
          coding_efficiency: q.(0.5, "ratio"),
          modulation_efficiency: q.(1, "bit/s/Hz")
        }),
      margin_policy: %{
        minimum_elevation: q.(10, "deg"),
        required_eb_n0: q.(3, "dB"),
        required_margin: q.(2, "dB")
      }
    }

    {contact, params}
  end
end

AtmosphereBench.run()
