defmodule Orbital.Components.Fidelity do
  @moduledoc "Build catalog and installed-component fidelity reports from exact binding selections."
  alias Orbital.Artifact.{Dataset, Encoding, Spec}
  alias Orbital.Components
  alias Orbital.Components.{Binding, FidelityDeclaration, Record}

  @doc "Report on every record in a catalog snapshot, including parts without a binding."
  def catalog(
        %{dataset: %Dataset{} = dataset, records: records, bindings: bindings} = snapshot,
        declarations
      )
      when is_map(records) and is_map(bindings) and is_list(declarations) do
    descriptor = Dataset.to_map(dataset)

    with {:ok, %Dataset{kind: "component.catalog", members: [_ | _]}} <-
           Dataset.from_map(descriptor),
         [] <- index_issues(records, Record) ++ index_issues(bindings, Binding),
         [] <- Enum.flat_map(declarations, &FidelityDeclaration.issues/1),
         targets = Map.new(declarations, &{&1["model"], &1}),
         true <- map_size(targets) == length(declarations),
         [] <- binding_issues(bindings, records, targets) do
      grouped =
        Enum.group_by(
          Map.values(bindings),
          &{&1["component"]["id"], &1["component"]["record_revision"]}
        )

      entries =
        for {id, record} <- Enum.sort(records) do
          pin =
            record |> Map.take(~w(id record_revision)) |> Map.put("sha256", Record.digest(record))

          pairs =
            for b <- Enum.sort_by(Map.get(grouped, id, []), &{&1["id"], &1["binding_revision"]}) do
              bp = b |> Map.take(~w(id binding_revision)) |> Map.put("sha256", Binding.digest(b))

              pair(b, bp, record["facts"], targets[b["model"]], %{})
              |> Map.put("origin", snapshot.binding_origins[{b["id"], b["binding_revision"]}])
            end

          entry = %{
            "origin" => snapshot.record_origins[id],
            "component" => pin,
            "bindings" => pairs
          }

          if pairs == [],
            do: Map.put(entry, "unbound_facts", fact_rows(record["facts"], %{}, [], true)),
            else: entry
        end

      {:ok,
       %{
         "schema_contract" => "component_fidelity_report.v1",
         "scope" => "catalog",
         "catalog" => descriptor,
         "entries" => entries
       }}
    else
      false -> error("duplicate model declaration")
      issues when is_list(issues) -> {:error, issues}
      _ -> error("invalid catalog dataset")
    end
  end

  def catalog(_, _), do: error("expected a catalog snapshot and model declarations")

  defp error(reason), do: {:error, [Spec.issue("$", reason)]}

  defp index_issues(index, module) do
    Enum.flat_map(index, fn {id, item} ->
      case module.issues(item) do
        [] ->
          revision = if module == Record, do: "record_revision", else: "binding_revision"

          if {item["id"], item[revision]} == id,
            do: [],
            else: [Spec.issue("$", "catalog index key differs from artifact id")]

        issues ->
          issues
      end
    end)
  end

  defp binding_issues(bindings, records, targets) do
    Enum.flat_map(bindings, fn {_, binding} ->
      record = records[{binding["component"]["id"], binding["component"]["record_revision"]}]

      case Components.resolve(binding, record) do
        {:ok, _} ->
          FidelityDeclaration.selection_issues(
            targets[binding["model"]],
            binding,
            record["kind"],
            "$.bindings"
          )

        {:error, issues} ->
          issues
      end
    end)
  end

  @doc false
  def compiled(design, snapshot, entries, evidence, targets, binding_paths) do
    rows =
      for group <- Enum.chunk_by(entries, & &1.index) do
        first = hd(group)
        component = first.binding["component"]
        facts = snapshot.records[first.record_key]["facts"]

        pairs =
          for e <- group do
            authored =
              for {{path, name}, paths} <- binding_paths, path == e.path, into: %{} do
                {name,
                 %{
                   "source" => "design_parameter",
                   "parameter" => Map.fetch!(design["parameters"], name),
                   "hardware_paths" => Enum.sort(paths)
                 }}
              end

            pair(e.binding, e.pin, facts, targets[e.binding["model"]], authored)
            |> Map.put("origin", snapshot.binding_origins[e.binding_key])
          end

        %{
          "origin" => snapshot.record_origins[first.record_key],
          "instance" => first.instance["id"],
          "quantity" => first.instance["quantity"],
          "component" => component,
          "bindings" => pairs
        }
      end

    %{
      "schema_contract" => "component_fidelity_report.v1",
      "scope" => "design",
      "compilation_sha256" => Encoding.content_digest(evidence),
      "entries" => rows
    }
  end

  defp pair(binding, pin, facts, declaration, authored) do
    params =
      Map.new(FidelityDeclaration.parameters(declaration, binding), fn {name, _} ->
        row =
          case binding["parameters"][name] do
            nil ->
              Map.get(authored, name, %{"source" => "not_bound"})

            selection ->
              fact = facts[selection["fact"]]

              spread =
                Map.has_key?(fact, "tolerance") or map_size(Map.take(fact, ~w(min typ max))) > 1

              %{
                "source" => "binding",
                "value" => fact[selection["statistic"]],
                "selection" => selection,
                "spread_unused" => spread,
                "ancestors" => ancestors(fact, facts)
              }
          end

        {name, row}
      end)

    effects =
      Map.new(~w(not_represented out_of_scope), fn key ->
        {key,
         Enum.map(declaration[key], fn e ->
           ids =
             for {id, f} <- facts,
                 f["property"] in e["properties"] or
                   (is_list(e["properties_except"]) and
                      f["property"] not in e["properties_except"]) or
                   Enum.any?(e["conditions"], &Map.has_key?(f["conditions"] || %{}, &1)),
                 do: id

           e |> Map.take(~w(id description)) |> Map.put("facts", Enum.sort(ids))
         end)}
      end)

    effects
    |> Map.merge(Map.take(declaration, ~w(model validation_record)))
    |> Map.merge(%{
      "binding" => pin,
      "parameters" => params,
      "facts" =>
        fact_rows(
          facts,
          params,
          effects["not_represented"] ++ effects["out_of_scope"],
          false
        )
    })
  end

  defp ancestors(fact, facts),
    do: visit(fact["source"]["inputs"] || [], facts, MapSet.new()) |> Enum.sort()

  defp visit([], _, seen), do: seen

  defp visit([id | rest], facts, seen) do
    if MapSet.member?(seen, id),
      do: visit(rest, facts, seen),
      else: visit((facts[id]["source"]["inputs"] || []) ++ rest, facts, MapSet.put(seen, id))
  end

  defp fact_rows(facts, params, effects, unbound) do
    selected =
      for {name, %{"selection" => s, "ancestors" => ancestors}} <- Enum.sort(params),
          do: {name, s["fact"], ancestors}

    used_ids =
      Enum.flat_map(selected, fn {_, id, ancestors} -> [id | ancestors] end) |> Enum.uniq()

    Map.new(facts, fn {id, f} ->
      direct = for {name, ^id, _} <- selected, do: name
      indirect = for {name, _, ids} <- selected, id in ids, do: name
      matching = for e <- effects, id in e["facts"], do: e["id"]

      alternatives =
        for other <- used_ids,
            direct == [] and indirect == [],
            facts[other]["property"] == f["property"],
            into: %{},
            do: {other, conditions(f["conditions"], facts[other]["conditions"])}

      usage =
        cond do
          unbound -> "unbound"
          direct != [] -> "selected"
          indirect != [] -> "ancestor"
          matching != [] or map_size(alternatives) > 0 -> "unused"
          true -> "unclassified"
        end

      {id,
       Map.merge(Map.take(f, ~w(type property source conditions)), %{
         "usage" => usage,
         "selected_by" => direct,
         "ancestor_of" => indirect,
         "effects" => matching,
         "alternatives" => alternatives
       })}
    end)
  end

  defp conditions(a, b) when a in [nil, %{}] or b in [nil, %{}], do: "unrecorded"
  defp conditions(a, b) when a == b, do: "equal"
  defp conditions(_, _), do: "different"
end
