# From orbital_bench: ERL_FLAGS='+S 1:1' mix run dev/transmission.exs
defmodule TransmissionBench do
  alias Orbital.Link.{Transmission, DownlinkLinkBudget}

  def run do
    fixture =
      Path.expand(
        "../../orbital_campaign/test/fixtures/base_artifacts/downlink_link_budget.v1.json",
        __DIR__
      )

    [old | _] = fixture |> File.read!() |> JSON.decode!()
    contact = old["contact_binding"]

    legacy =
      Map.take(
        old,
        ~w(access_window geometry spacecraft_terminal ground_terminal rf_link margin_policy)
      )
      |> Map.merge(Map.take(old["provenance"], ~w(source source_revision)))

    mode = %{
      "id" => "qpsk",
      "source" => "Synthetic benchmark",
      "net_bits_per_symbol" => 0.95,
      "symbol_rates_sps" => [250_000, 1_000_000],
      "roll_off" => 0.25,
      "implementation_loss_db" => 1,
      "modulation_loss_db" => 0,
      "threshold" => %{
        "basis" => "es_n0",
        "value_db" => 1,
        "target" => %{"metric" => "per", "probability" => 1.0e-7}
      }
    }

    input =
      legacy
      |> Map.update!("margin_policy", &Map.delete(&1, "required_eb_n0"))
      |> Map.update!("rf_link", fn rf ->
        rf
        |> Map.drop(~w(occupied_bandwidth coding_efficiency modulation_efficiency))
        |> Map.merge(%{
          "transmission" => mode,
          "allocated_bandwidth" => %{"value" => 1.25e6, "unit" => "Hz"}
        })
      end)

    for {label, params} <- [{"historical", legacy}, {"transmission", input}] do
      build = fn -> DownlinkLinkBudget.build(contact, params) end
      b = build.()
      :ok = DownlinkLinkBudget.validate_artifact(b)
      measure("#{label} build", 1000, build)
      measure("#{label} validate", 1000, fn -> DownlinkLinkBudget.validate_artifact(b) end)
    end

    for n <- [1, 16, 64] do
      declaration = Map.put(mode, "symbol_rates_sps", Enum.map(1..n, &(&1 * 10000)))
      prepare = fn -> Transmission.prepare(declaration, 1.25e6, 2) end
      {:ok, f} = prepare.()
      measure("prepare #{n}", 5000, prepare)
      measure("evaluate #{n}", 200_000, fn -> Transmission.evaluate(f, 55) end)
    end
  end

  defp measure(label, n, fun) do
    Enum.each(1..500, fn _ -> fun.() end)

    times =
      for _ <- 1..9 do
        {us, :ok} = :timer.tc(fn -> Enum.each(1..n, fn _ -> fun.() end) end)
        us / n
      end

    IO.puts("#{label}: #{Float.round(Enum.at(Enum.sort(times), 4), 4)} µs/call")
  end
end

TransmissionBench.run()
