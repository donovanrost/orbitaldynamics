defmodule Orbital.DataStorage do
  @moduledoc "Replayable data budgets for bounded spacecraft recorders."
  alias Orbital.Artifact.Encoding
  alias Orbital.DataStorage.{Latency, Ledger}

  @doc "Reduce a map of spacecraft ledgers. All volumes are bits and all epochs are seconds."
  def budget(assets, policy \\ %{})
      when is_map(assets) and map_size(assets) > 0 and is_map(policy) do
    {results, pieces} =
      Enum.map_reduce(Enum.sort(assets), [], fn {id, asset}, all ->
        unless is_binary(id) and id != "", do: raise(ArgumentError, "missing spacecraft identity")

        case asset["coverage"] do
          "supported" ->
            {result, pieces} = Ledger.reduce(asset)
            {{id, result}, [pieces | all]}

          "indeterminate" ->
            unless is_list(asset["reasons"]) and asset["reasons"] != [],
              do: raise(ArgumentError, "missing coverage reasons")

            {{id, %{"incomplete_reason" => "unknown_evidence"}}, all}

          _ ->
            raise ArgumentError, "invalid coverage"
        end
      end)

    totals =
      Enum.reduce(results, %{}, fn {_, r}, sum ->
        Map.merge(sum, Map.get(r, "totals", %{}), fn _, a, b -> a + b end)
      end)

    coverage =
      if Enum.all?(assets, fn {_, a} -> a["coverage"] == "supported" end),
        do: "supported",
        else: "indeterminate"

    fleet = %{
      "coverage" => coverage,
      "covered_totals" => totals,
      "latency" => Latency.summary(List.flatten(pieces)),
      "censored_delivered_bit" =>
        Enum.sum(for {_, r} <- results, do: Map.get(r, "censored_delivered_bit", 0))
    }

    core = %{
      "schema_contract" => "data_budget.v1",
      "playback" => "fifo",
      "overflow" => "reject_incoming",
      "delivery" => "end_of_transmission",
      "assets" => assets,
      "spacecraft" => Map.new(results),
      "fleet" => fleet,
      "policy" => policy,
      "closure" => closure(policy, fleet, results)
    }

    Map.put(core, "id", "data_budget:" <> Encoding.content_digest(core))
  end

  def replay(%{"assets" => assets, "policy" => policy} = saved) do
    if budget(assets, policy) == saved,
      do: :ok,
      else: {:error, "budget differs from ledger replay"}
  rescue
    _ -> {:error, "invalid data budget ledger"}
  end

  def replay(_), do: {:error, "invalid data budget"}

  def markdown(budget) do
    rows =
      for {id, r} <- Enum.sort(budget["spacecraft"]) do
        case r do
          %{"totals" => t} ->
            "| #{id} | #{t["generated_bit"]} | #{t["delivered_bit"]} | #{t["overflow_bit"] + t["write_rejected_bit"]} | #{t["backlog_bit"]} |"

          _ ->
            "| #{id} | indeterminate | — | — | — |"
        end
      end

    Enum.join(
      [
        "# Data budget",
        "",
        "| Spacecraft | Generated (bit) | Delivered (bit) | Lost (bit) | Backlog (bit) |",
        "|---|---:|---:|---:|---:|" | rows
      ],
      "\n"
    ) <> "\n"
  end

  defp closure(policy, _, _) when map_size(policy) == 0, do: %{}

  defp closure(policy, fleet, results) do
    totals = fleet["covered_totals"]

    values =
      for {k, value} <- policy, into: %{} do
        if k != "require_link_derived_capacity" and not (is_number(value) and value >= 0),
          do: raise(ArgumentError, "invalid closure bound")

        margin =
          case k do
            "max_lost_bit" ->
              value - Map.get(totals, "overflow_bit", 0) -
                Map.get(totals, "write_rejected_bit", 0)

            "max_backlog_bit" ->
              value - Map.get(totals, "backlog_bit", 0)

            "require_link_derived_capacity" when is_boolean(value) ->
              missing =
                for {_, r} <- results,
                    {_, c} <- Map.get(r, "contacts", %{}),
                    c["delivered_bit"] > 0 and c["capacity_kind"] == "declared_rate",
                    do: c

              if value, do: -length(missing), else: 0

            "max_product_latency_s" ->
              products =
                for {_, r} <- results,
                    {_, s} <- Map.get(r, "sources", %{}),
                    s["generated_bit"] > 0,
                    do: s

              if fleet["censored_delivered_bit"] > 0 or
                   Enum.any?(products, &(&1["product_latency_s"] == :null)),
                 do: :null,
                 else:
                   value - Enum.max(Enum.map(products, & &1["product_latency_s"]), fn -> 0 end)

            _ ->
              raise ArgumentError, "invalid closure criterion"
          end

        {k, if(fleet["coverage"] == "supported", do: margin, else: :null)}
      end

    verdict =
      cond do
        Enum.any?(values, fn {_, v} -> is_number(v) and v < 0 end) -> "does_not_close"
        Enum.any?(values, fn {_, v} -> v == :null end) -> "indeterminate"
        true -> "closes"
      end

    %{"verdict" => verdict, "margins" => values}
  end
end
