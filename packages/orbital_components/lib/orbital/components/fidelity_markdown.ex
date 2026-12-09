defmodule Orbital.Components.FidelityMarkdown do
  @moduledoc "Render a component fidelity report as a human-readable Markdown index."

  def render(report) do
    [
      "# Component fidelity report",
      "Coverage includes facts present in each pinned component record. Each binding selects point values for one model variant. See the JSON report for exact pins and source locations.",
      Enum.map(report["entries"], &entry/1)
    ]
    |> List.flatten()
    |> Enum.join("\n\n")
    |> Kernel.<>("\n")
  end

  defp entry(e) do
    pin = e["component"]
    installation = if e["instance"], do: " · #{e["instance"]} (×#{e["quantity"]})", else: ""
    title = "## #{pin["id"]} · revision #{pin["record_revision"]}#{installation}"

    origin =
      case e["origin"] do
        nil ->
          []

        info ->
          docs =
            Enum.map_join(Enum.sort(info["documents"]), ", ", fn {id, status} ->
              "`#{id}` " <> document_status(status)
            end)

          [
            "Record layer `#{info["id"]}` (#{info["distribution"]}). Curation is #{info["curation"]}." <>
              if(docs == "", do: "", else: " Document bytes: #{docs}.")
          ]
      end

    [
      title,
      origin
      | case e["bindings"] do
          [] -> ["No bound model. All recorded facts are unbound.", facts(e["unbound_facts"])]
          bindings -> Enum.map(bindings, &binding_section/1)
        end
    ]
  end

  defp document_status("verified"), do: "matches its cited SHA-256"
  defp document_status("not_supplied"), do: "not supplied (SHA-256 pinned)"
  defp document_status("unpinned"), do: "not supplied, no SHA-256 pinned"

  defp binding_section(b) do
    [
      "### #{b["model"]["variant"]}",
      "Binding `#{b["binding"]["id"]}`, revision #{b["binding"]["binding_revision"]}. Validation evidence: #{b["validation_record"] || "no linked validation record"}.",
      if(b["origin"],
        do: ["Binding layer `#{b["origin"]["id"]}` (#{b["origin"]["distribution"]})."],
        else: []
      ),
      "#### Binding parameters",
      b["parameters"]
      |> Enum.sort()
      |> Enum.map_join("\n", fn {name, p} -> "- `#{name}` — " <> parameter(p) end),
      "#### Recorded facts",
      facts(b["facts"]),
      effects("Effects outside the model", b["not_represented"]),
      effects("Other out-of-scope properties", b["out_of_scope"])
    ]
  end

  defp parameter(%{"source" => "not_bound"}), do: "No fact selected."

  defp parameter(%{"source" => "design_parameter", "parameter" => p}),
    do: "Design input, #{quantity(p["value"], p["unit"])}. " <> pedigree(p["source"])

  defp parameter(p) do
    s = p["selection"]
    spread = if p["spread_unused"], do: " Range or tolerance is unused.", else: ""
    "#{quantity(p["value"], s["unit"])} from `#{s["fact"]}` (#{s["statistic"]})." <> spread
  end

  defp facts(rows),
    do:
      rows
      |> Enum.sort()
      |> Enum.map_join("\n", fn {id, f} ->
        uses =
          for {key, label} <- [
                {"selected_by", "selected by"},
                {"ancestor_of", "input to"},
                {"effects", "matches"}
              ],
              f[key] != [],
              do: "#{label} #{Enum.join(f[key], ", ")}"

        alternatives =
          for {other, relation} <- Enum.sort(f["alternatives"]),
              do: "same property as #{other} (conditions #{relation})"

        conds =
          if map_size(f["conditions"] || %{}) == 0,
            do: "No conditions recorded.",
            else: "Recorded conditions: #{condition_text(f["conditions"])}."

        "- `#{id}` (#{f["type"]}) — #{Enum.join([f["usage"] | uses ++ alternatives], ", ")}. #{pedigree(f["source"])} #{conds}"
      end)

  defp quantity(value, "1"), do: "#{value} (dimensionless)"
  defp quantity(value, unit), do: "#{value} #{unit}"

  defp condition_text(conditions) do
    conditions
    |> Enum.sort()
    |> Enum.map_join(", ", fn
      {name, %{"text" => text}} -> "#{name} #{text}"
      {name, %{"value" => value, "unit" => unit}} -> "#{name} #{quantity(value, unit)}"
    end)
  end

  defp pedigree(%{"method" => m}), do: "Derived. " <> m
  defp pedigree(%{"basis" => b}), do: "Assumed. " <> b
  defp pedigree(s), do: "#{String.capitalize(s["transcription"])} from `#{s["document"]}`."
  defp effects(_, []), do: []

  defp effects(title, rows),
    do: [
      "#### " <> title,
      Enum.map_join(rows, "\n", fn e ->
        matches =
          if e["facts"] == [],
            do: "No matching fact in this record.",
            else: "Matching facts: #{Enum.join(e["facts"], ", ")}."

        "- #{e["description"]} #{matches}"
      end)
    ]
end
