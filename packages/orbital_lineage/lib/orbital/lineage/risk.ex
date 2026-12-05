defmodule Orbital.Lineage.Risk do
  @moduledoc """
  The risk stage: risk indicator rows built from a family's provenance summary.

  A declaration is

      %{
        gate: [conditions, ...],   # every group (see Orbital.Lineage.Flags) must hold
        rows: [row_declaration]
      }

  and `rows/2` returns the rows for one summary (`[]` when the gate does not hold).

  A row declaration is `%{fields: template}`, giving one row, or
  `%{expand: field, fields: template}`, giving one row per item of every list of the map in
  `field` (`%{group => [item]}`), optionally dropping rows with `skip_unless: {binding, values}`.
  Optional `bind: %{name => value expression}` names values the template and text parts refer
  to. `nil` fields are dropped.

  Value expressions in a template:

    * `{:const, value}` - a constant;
    * `{:copy, field}` - the summary's value;
    * `:item` / `:group` - the expanded item and its map key;
    * `{:list, :item}` - the item as a one-element list;
    * `{:indexed, field}` - the item's position in `group`'s list of the summary map `field`
      picks the same position of the group's list in `field`, else its first element;
    * `{:found_in, field}` - the key of the summary map `field` (`%{key => [item]}`) whose list
      holds the item;
    * `{:keys, field}` - the sorted, encoded keys of the summary map `field`;
    * `{:keys_and_list, field, list_field}` - those keys plus the list `list_field`, sorted;
    * `{:bound, name}` - a bound value;
    * `{:text, parts}` - strings and the other expressions concatenated.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Flags

  @doc "The risk rows of `summary` (see the module documentation)."
  @spec rows(map(), map()) :: [map()]
  def rows(declaration, summary) do
    if Enum.all?(declaration.gate, &Flags.holds?(&1, summary)) do
      Enum.flat_map(declaration.rows, &expand(&1, summary))
    else
      []
    end
  end

  defp expand(%{expand: field} = row, summary) do
    for {group, items} <- Map.get(summary, field, %{}),
        {item, index} <- items |> List.wrap() |> Enum.with_index(),
        built = build(row, summary, %{item: item, group: group, index: index}),
        built != nil,
        do: built
  end

  defp expand(row, summary), do: List.wrap(build(row, summary, %{}))

  defp build(row, summary, context) do
    bound =
      Map.new(Map.get(row, :bind, %{}), fn {name, expression} ->
        {name, value(expression, summary, context, %{})}
      end)

    if skip?(row, bound) do
      nil
    else
      row.fields
      |> Map.new(fn {field, expression} ->
        {field, value(expression, summary, context, bound)}
      end)
      |> Encoding.compact_map()
    end
  end

  defp skip?(%{skip_unless: {name, values}}, bound), do: Map.get(bound, name) not in values
  defp skip?(_row, _bound), do: false

  defp value({:const, value}, _summary, _context, _bound), do: value
  defp value({:copy, field}, summary, _context, _bound), do: Map.get(summary, field)
  defp value(:item, _summary, context, _bound), do: context.item
  defp value(:group, _summary, context, _bound), do: context.group
  defp value({:list, :item}, _summary, context, _bound), do: List.wrap(context.item)
  defp value({:bound, name}, _summary, _context, bound), do: Map.get(bound, name)

  defp value({:indexed, field}, summary, context, _bound) do
    ids = summary |> Map.get(field, %{}) |> Map.get(context.group, [])
    Enum.at(ids, context.index) || List.first(ids)
  end

  defp value({:found_in, field}, summary, context, _bound) do
    summary
    |> Map.get(field, %{})
    |> Enum.find_value(fn {key, items} -> if context.item in List.wrap(items), do: key end)
  end

  defp value({:keys, field}, summary, _context, _bound),
    do: summary |> Map.get(field, %{}) |> keys() |> sorted()

  defp value({:keys_and_list, field, list_field}, summary, _context, _bound) do
    ((summary |> Map.get(field, %{}) |> keys()) ++ List.wrap(Map.get(summary, list_field, [])))
    |> sorted()
  end

  defp value({:text, parts}, summary, context, bound) do
    Enum.map_join(parts, fn
      part when is_binary(part) -> part
      expression -> expression |> value(summary, context, bound) |> to_string()
    end)
  end

  defp keys(%{} = map), do: Map.keys(map)
  defp keys(_other), do: []

  defp sorted(values) do
    values
    |> List.wrap()
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
