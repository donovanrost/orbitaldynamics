# BUG-INT-4 audit, step 1 (run in the NEW tree).
#
#   cd packages/orbital_dynamics
#   mix run ../../refactor/scripts/BF2/null_audit_generate.exs /abs/path/corpus.json
#
# For every spec-backed contract, takes up to 3 base artifacts from study_results/, sets every
# declared field (nested objects, first list element) that holds a value to null (and, as a
# control, to a value of the wrong kind), and records
# the spec validator's outcome. The OLD tree runs the same corpus with null_audit_old.exs and
# null_audit_compare.py lists the fields the old validator accepted as null but the spec rejects.
alias Orbital.Artifact.{Catalog, Spec.Equivalence}

[out] = System.argv()

defmodule BF2.NullWalk do
  def walk(fields, map, steps, path) when is_map(map) do
    Enum.flat_map(fields, fn field ->
      here = steps ++ [field.name]
      fpath = "#{path}.#{field.name}"
      value = Map.get(map, field.name)
      own = if value != nil, do: [{fpath, here}], else: []
      own ++ descend(field.type, value, here, fpath)
    end)
  end

  def walk(_fields, _map, _steps, _path), do: []

  defp descend({:object, fields, _}, %{} = v, steps, path), do: walk(fields, v, steps, path)

  defp descend({:nested, module, _}, %{} = v, steps, path),
    do: walk(module.__spec__().fields, v, steps, path)

  defp descend({:contract, name, _}, %{} = v, steps, path) do
    case Orbital.Artifact.Catalog.fetch(name) do
      {:ok, _module, %{"spec_module" => spec}} -> walk(spec.__spec__().fields, v, steps, path)
      _ -> []
    end
  end

  defp descend({:list_of, item, _}, [first | _], steps, path),
    do: descend(item, first, steps ++ [0], path <> "[0]")

  defp descend(_type, _value, _steps, _path), do: []

  def put(map, [key], v) when is_map(map), do: Map.put(map, key, v)

  def put(list, [0 | rest], v) when is_list(list) and rest != [],
    do: List.update_at(list, 0, &put(&1, rest, v))

  def put(map, [key | rest], v) when is_map(map),
    do: Map.update!(map, key, &put(&1, rest, v))

  def get(value, []), do: value
  def get(list, [0 | rest]) when is_list(list), do: get(hd(list), rest)
  def get(map, [key | rest]), do: get(Map.fetch!(map, key), rest)

  # A value of the wrong kind, to tell fields the old validator type-checks from unchecked ones.
  def wrong(v) when is_binary(v), do: 123
  def wrong(v) when is_number(v) or is_boolean(v), do: "not_a_value"
  def wrong(_), do: "not_a_value"
end

rows =
  for {name, %{"spec_module" => spec}} <- Catalog.contracts() |> Enum.sort(),
      matcher =
        if(name == "campaign_plan.v1",
          do: &(is_map(&1) and &1["planner"] == "campaign_planner.v1" and is_list(&1["ranked_timelines"])),
          else: &Equivalence.matches?(&1, spec)
        ),
      artifacts = Equivalence.find_artifacts("study_results", matcher),
      {artifact, index} <- artifacts |> Enum.take(3) |> Enum.with_index(),
      {path, steps} <- BF2.NullWalk.walk(spec.__spec__().fields, artifact, [], "$") do
    bad = BF2.NullWalk.wrong(BF2.NullWalk.get(artifact, steps))

    for {kind, value} <- [{"null", nil}, {"bad", bad}] do
      mutated = BF2.NullWalk.put(artifact, steps, value)
      {_status, report} = Catalog.validate(mutated, contract: name)
      issues = for %{"severity" => "error"} = i <- report["errors"], do: [i["path"], i["message"]]

      %{
        "contract" => name,
        "label" => "#{kind}:#{path}@#{index}",
        "kind" => kind,
        "path" => path,
        "artifact" => mutated,
        "new_accept" => issues == [],
        "new_issues" => issues
      }
    end
  end
  |> List.flatten()

File.write!(out, JSON.encode!(rows))
IO.puts("#{length(rows)} null mutations over #{rows |> Enum.map(& &1["contract"]) |> Enum.uniq() |> length()} contracts -> #{out}")
