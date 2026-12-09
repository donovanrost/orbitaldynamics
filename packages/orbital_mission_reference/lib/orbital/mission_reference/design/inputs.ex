defmodule Orbital.MissionReference.Design.Inputs do
  @moduledoc false
  alias Orbital.Artifact.Spec

  # Keep a value and its origin together through assembly, including structured
  # inputs such as phase maps. Split them only when the hardware paths are known.
  def parameter(params, name, unit) do
    case params[name] do
      %{"value" => value} = p
      when (is_nil(unit) and not is_map_key(p, "unit")) or
             (not is_nil(unit) and :erlang.map_get("unit", p) == unit) ->
        {:value, value,
         %{"parameter" => %{"name" => name, "subtree_path" => "$.parameters.#{name}.value"}}}

      nil ->
        {:error, Spec.issue("$.parameters.#{name}", "required parameter")}

      _ ->
        {:error,
         Spec.issue(
           "$.parameters.#{name}.unit",
           if(unit, do: "expected #{unit}", else: "omit unit for this configuration")
         )}
    end
  end

  # This input supplies a binding slot for these installed packs. Preserve that
  # relationship while materializing the final hardware paths.
  def binding_parameter(entries, params, name, unit) do
    case parameter(params, name, unit) do
      {:value, value, origin} -> {:binding_parameter, value, origin, Enum.map(entries, & &1.path)}
      error -> error
    end
  end

  def fact(entry, name, unit_index \\ nil) do
    selection = entry.binding["parameters"][name]

    reference =
      Map.merge(selection, %{
        "instance" => entry.instance["id"],
        "binding" => entry.pin["id"],
        "parameter" => name
      })

    reference = if unit_index, do: Map.put(reference, "unit_index", unit_index), else: reference
    {:value, entry.values[name], %{"fact" => reference}}
  end

  def selected(entry, name) do
    pin = entry.pin

    derived(entry.values[name], "selected_binding_parameter", [
      entry.path,
      ~s($snapshot.bindings["#{pin["id"]}"]["#{pin["binding_revision"]}"].parameters.#{name})
    ])
  end

  def derived(value, rule, inputs),
    do: {:value, value, %{"derived" => %{"rule" => rule, "inputs" => inputs}}}

  # Preserve every operand of a hardware derivation in the final provenance.
  def calculate(rule, operands, fun) do
    case Enum.find(operands, &match?({:error, _}, &1)) do
      nil ->
        values = Enum.map(operands, &elem(&1, 1))
        value = if :null in values, do: :null, else: apply(fun, values)
        {:calculation, value, rule, operands}

      error ->
        error
    end
  end

  defp sources({:binding_parameter, _, %{"parameter" => p}, _}), do: [p["subtree_path"]]
  defp sources({:value, _, %{"parameter" => p}}), do: [p["subtree_path"]]
  defp sources({:value, _, %{"derived" => d}}), do: d["inputs"]

  defp sources({:calculation, _, _, inputs}), do: Enum.flat_map(inputs, &sources/1)

  def materialize(tree),
    do: walk(tree, "$", %{origins: %{}, binding_paths: %{}, parameters: [], errors: []})

  defp walk({:error, error}, _, acc), do: {nil, %{acc | errors: [error | acc.errors]}}

  defp walk({:binding_parameter, value, origin, entries}, path, acc) do
    name = origin["parameter"]["name"]

    paths =
      Enum.reduce(entries, acc.binding_paths, fn entry, paths ->
        Map.update(paths, {entry, name}, [path], &[path | &1])
      end)

    walk({:value, value, origin}, path, %{acc | binding_paths: paths})
  end

  defp walk({:calculation, value, rule, operands}, path, acc) do
    acc = Enum.reduce(operands, acc, fn operand, state -> elem(walk(operand, path, state), 1) end)
    walk(derived(value, rule, Enum.flat_map(operands, &sources/1)), path, acc)
  end

  defp walk({:value, value, %{"parameter" => p} = origin}, path, acc) do
    {value,
     %{
       acc
       | origins: Map.put(acc.origins, path, origin),
         parameters: [p["name"] | acc.parameters]
     }}
  end

  defp walk({:value, value, origin}, path, acc), do: {value, put_in(acc.origins[path], origin)}

  defp walk(list, path, acc) when is_list(list) do
    Enum.map_reduce(Enum.with_index(list), acc, fn {item, index}, state ->
      walk(item, "#{path}[#{index}]", state)
    end)
  end

  defp walk(map, path, acc) when is_map(map) do
    {pairs, acc} =
      Enum.map_reduce(map, acc, fn {key, item}, state ->
        {value, state} = walk(item, "#{path}.#{key}", state)
        {{key, value}, state}
      end)

    {Map.new(pairs), acc}
  end
end
