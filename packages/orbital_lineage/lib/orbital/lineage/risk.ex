defmodule Orbital.Lineage.Risk do
  @moduledoc """
  The risk stage: risk indicator rows built from a family's provenance summary.

  A declaration is

      %{
        gate: [conditions, ...],   # every group (see Orbital.Lineage.Flags) must hold
        rows: [row_declaration]
      }

  and `rows/2` returns the rows for one summary (`[]` when the gate does not hold or the summary is
  not a map). The same engine builds indicator rows from any string-keyed map (an event, for
  instance): `rows/2` with an empty gate.

  A row declaration is `%{fields: template}`, giving one row, or
  `%{expand: field, fields: template}`, giving one row per item of every list of the map in
  `field` (`%{group => [item]}`), optionally dropping rows with `skip_unless: {binding, values}`.
  Optional `bind: %{name => value expression}` (a keyword list binds in order, each name visible
  to the next) names values the template and text parts refer to. `copy: [field]` copies those
  summary fields under their own names; `keys: %{name => field}` sets `name` to `{:keys, field}`;
  `merge: fun` adds the map `fun.(summary)` returns (field
  names computed from the data). `nil` fields are dropped.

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
    * `{:text, parts}` - strings and the other expressions concatenated (`nil` renders as `""`);
    * `{:values, field}` - the values of the summary map `field`;
    * `{:union, expressions}` - the sorted, encoded, distinct elements of the listed expressions
      (`{:copy, _}`, `{:keys, _}`, `{:values, _}`, ...) flattened;
    * `{:first, expressions}` - the first truthy value (`||`);
    * `{:priority, expression, order}` - the first of `order` the list `expression` holds, else its
      first element;
    * `{:if_any_in, expressions, values, then, otherwise}` - `then` when any expression's value is
      one of `values`;
    * `{:keys_except, field, keys}` - `{:keys, field}` without `keys`;
    * `{:nested_values, field, key}` - the values of `key` in each map of the summary map `field`,
      flattened (to be sorted by `{:union, _}`);
    * `{:tokens, [{field, token}]}` - the tokens whose summary field is a positive number;
    * `{:cond, [{conditions, expression}], default}` - the expression of the first group of
      `Orbital.Lineage.Flags` conditions that holds over the summary, else `default`;
    * `{:fun, fun}` - `fun.(summary)`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Flags

  @doc "The risk rows of `summary` (see the module documentation)."
  @spec rows(map(), map()) :: [map()]
  def rows(declaration, %{} = summary) do
    if Enum.all?(declaration.gate, &Flags.holds?(&1, summary)) do
      Enum.flat_map(declaration.rows, &expand(&1, summary))
    else
      []
    end
  end

  def rows(_declaration, _summary), do: []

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
      row
      |> Map.get(:bind, [])
      |> Enum.reduce(%{}, fn {name, expression}, bound ->
        Map.put(bound, name, value(expression, summary, context, bound))
      end)

    if skip?(row, bound) do
      nil
    else
      copied =
        Map.new(Map.get(row, :copy, []), &{&1, Map.get(summary, &1)})
        |> Map.merge(
          Map.new(Map.get(row, :keys, %{}), fn {name, field} ->
            {name, value({:keys, field}, summary, context, bound)}
          end)
        )

      merged = row |> Map.get(:merge) |> merge(summary)

      fields =
        Map.new(row.fields, fn {field, expression} ->
          {field, value(expression, summary, context, bound)}
        end)

      copied |> Map.merge(merged) |> Map.merge(fields) |> Encoding.compact_map()
    end
  end

  defp merge(nil, _summary), do: %{}
  defp merge(fun, summary), do: fun.(summary)

  defp skip?(%{skip_unless: {name, values}}, bound), do: Map.get(bound, name) not in values
  defp skip?(_row, _bound), do: false

  defp value({:const, value}, _summary, _context, _bound), do: value
  defp value({:copy, field}, summary, _context, _bound), do: Map.get(summary, field)
  defp value({:fun, fun}, summary, _context, _bound), do: fun.(summary)

  defp value({:keys_except, field, drop}, summary, _context, _bound),
    do: summary |> Map.get(field) |> keys() |> Kernel.--(drop) |> sorted()

  defp value({:nested_values, field, key}, summary, _context, _bound) do
    summary
    |> Map.get(field)
    |> values()
    |> Enum.flat_map(fn
      %{} = nested -> List.wrap(Map.get(nested, key))
      _other -> []
    end)
  end

  defp value({:tokens, pairs}, summary, _context, _bound) do
    for {field, token} <- pairs, Flags.holds?([{:positive, field}], summary), do: token
  end

  defp value({:cond, clauses, default}, summary, context, bound) do
    case Enum.find(clauses, fn {conditions, _expression} -> Flags.holds?(conditions, summary) end) do
      {_conditions, expression} -> value(expression, summary, context, bound)
      nil -> value(default, summary, context, bound)
    end
  end

  defp value({:values, field}, summary, _context, _bound),
    do: summary |> Map.get(field) |> values()

  defp value({:union, parts}, summary, context, bound),
    do: parts |> Enum.map(&union_part(&1, summary, context, bound)) |> sorted()

  defp value({:first, expressions}, summary, context, bound),
    do: Enum.find_value(expressions, &value(&1, summary, context, bound))

  defp value({:priority, expression, order}, summary, context, bound) do
    values = value(expression, summary, context, bound)
    Enum.find(order, &(&1 in values)) || List.first(values)
  end

  defp value({:if_any_in, expressions, values, then, otherwise}, summary, context, bound) do
    if Enum.any?(expressions, &(value(&1, summary, context, bound) in values)),
      do: value(then, summary, context, bound),
      else: value(otherwise, summary, context, bound)
  end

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

  defp union_part({:keys, field}, summary, _context, _bound),
    do: summary |> Map.get(field) |> keys()

  defp union_part(expression, summary, context, bound),
    do: value(expression, summary, context, bound)

  defp values(%{} = map), do: Map.values(map)
  defp values(_other), do: []

  @doc "The sorted, encoded keys of the map under `field` of `summary` (`[]` when it is no map)."
  @spec keys(map(), String.t()) :: [term()]
  def keys(summary, field), do: summary |> Map.get(field) |> keys() |> sorted()

  defp keys(%{} = map), do: Map.keys(map)
  defp keys(_other), do: []

  @doc "The distinct, encoded, non-blank elements of `values` (flattened), sorted."
  @spec sorted(term()) :: [term()]
  def sorted(values) do
    values
    |> List.wrap()
    |> List.flatten()
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end
end
