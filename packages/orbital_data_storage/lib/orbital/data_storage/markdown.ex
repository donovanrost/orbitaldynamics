defmodule Orbital.DataStorage.Markdown do
  @moduledoc false

  def render(budget) do
    spacecraft = Enum.sort(budget["spacecraft"])

    totals =
      for {id, %{"totals" => t}} <- spacecraft do
        [
          id,
          mbit(t["generated_bit"]),
          mbit(t["delivered_bit"]),
          mbit(t["overflow_bit"] + t["write_rejected_bit"]),
          mbit(t["backlog_bit"])
        ]
      end

    coverage =
      for {id, asset} <- Enum.sort(budget["assets"]),
          do: [id, asset["coverage"], Enum.join(Map.get(asset, "reasons", []), ", ")]

    latency =
      for {id, r} <- [{"Fleet", budget["fleet"]} | spacecraft], l = r["latency"], is_map(l) do
        [
          id,
          mbit(l["known_bit"]),
          mbit(r["censored_delivered_bit"])
          | Enum.map(~w(min_s mean_s p50_s p90_s p99_s max_s), &l[&1])
        ]
      end

    contacts =
      for {id, r} <- spacecraft, {c, flow} <- Enum.sort(Map.get(r, "contacts", %{})) do
        [
          id,
          c,
          mbit(flow["offered_bit"]),
          mbit(flow["delivered_bit"]),
          mbit(flow["store_empty_bit"]),
          mbit(flow["rate_limited_bit"]),
          flow["capacity_kind"],
          flow["capacity_id"]
        ]
      end

    sources =
      for {id, r} <- spacecraft, {s, flow} <- Enum.sort(Map.get(r, "sources", %{})) do
        [
          id,
          s,
          flow["source_kind"],
          mbit(flow["generated_bit"]),
          mbit(flow["delivered_bit"]),
          mbit(flow["overflow_bit"] + flow["write_rejected_bit"]),
          mbit(flow["backlog_bit"]),
          flow["completion_s"],
          flow["product_latency_s"],
          flow["incomplete_reason"]
        ]
      end

    [
      "# Data budget",
      section(
        "Recorder totals",
        ["Spacecraft", "Generated (Mbit)", "Delivered (Mbit)", "Lost (Mbit)", "Backlog (Mbit)"],
        totals
      ),
      closure(budget["closure"]),
      section("Coverage", ["Spacecraft", "Status", "Reasons"], coverage),
      section(
        "Latency",
        [
          "Scope",
          "Known age (Mbit)",
          "Censored (Mbit)",
          "Min (s)",
          "Mean (s)",
          "p50 (s)",
          "p90 (s)",
          "p99 (s)",
          "Max (s)"
        ],
        latency
      ),
      section(
        "Contacts",
        [
          "Spacecraft",
          "Contact",
          "Offered (Mbit)",
          "Delivered (Mbit)",
          "Store empty (Mbit)",
          "Rate limited (Mbit)",
          "Capacity kind",
          "Capacity ID"
        ],
        contacts
      ),
      section(
        "Sources",
        [
          "Spacecraft",
          "Source",
          "Kind",
          "Generated (Mbit)",
          "Delivered (Mbit)",
          "Lost (Mbit)",
          "Backlog (Mbit)",
          "Completion epoch (s)",
          "Product latency (s)",
          "Incomplete reason"
        ],
        sources
      )
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join("\n\n")
    |> Kernel.<>("\n")
  end

  defp closure(%{"verdict" => v, "margins" => m}) do
    rows =
      for {k, margin} <- Enum.sort(m) do
        cond do
          String.ends_with?(k, "_bit") ->
            [k, if(is_number(margin), do: mbit(margin), else: margin), "Mbit"]

          String.ends_with?(k, "_s") ->
            [k, margin, "s"]

          true ->
            [k, margin, "contacts"]
        end
      end

    "## Closure\n\n#{v}\n\n" <> table(["Criterion", "Margin", "Unit"], rows)
  end

  defp closure(_), do: nil
  defp section(title, _, []), do: "## #{title}\n\nNone."
  defp section(title, head, rows), do: "## #{title}\n\n" <> table(head, rows)

  defp table(head, rows) do
    [head, List.duplicate("---", length(head)) | rows]
    |> Enum.map_join("\n", fn row -> "| " <> Enum.map_join(row, " | ", &display/1) <> " |" end)
  end

  defp mbit(v), do: v / 1_000_000
  defp display(v) when v in [nil, :null, ""], do: "—"
  defp display(v) when is_float(v), do: :erlang.float_to_binary(v, [:compact, decimals: 6])
  defp display(v), do: v |> to_string() |> String.replace("|", "\\|") |> String.replace("\n", " ")
end
