defmodule Orbital.Lineage.Flags do
  @moduledoc """
  Boolean "pressure" flags derived from a map of projected fields, declared as data.

  A flag is `{name, conditions}` (or `{name, conditions, :true_or_nil}`). It is `true` when any
  of its conditions holds. `:true_or_nil` flags are `true` or `nil`, so that a later
  `compact_map/1` drops them. Flags are evaluated in order and a condition can refer to an
  earlier flag with `{:flag, name}`.

  Conditions, over the `fields` map:

    * `{:positive, field}` - the value (`nil` counts as `0`) is greater than zero
    * `{:positive_sum, fields}` - the sum of the values is greater than zero
    * `{:nonempty_list, field}` - the value wrapped in a list is not empty
    * `{:nonempty_map, field}` - the value is a map with entries
    * `{:any_nonempty_map, fields}` - any of the values is a map with entries
    * `{:present, field}` - the value is not `nil`
    * `{:positive_at, field, key}` - the integer under `key` in the map value (see `Aggregate.integer/2`) is
      greater than zero
    * `{:map_except, field, keys}` - the map value still has entries without `keys`
    * `{:map_key_prefix, field, prefix}` - the map value has a string key starting with `prefix`
    * `{:member, field, value}` - `value` is an element of the value wrapped in a list
    * `{:any_present, fields}` - any value is a non-empty map or list, or another non-`nil` value
    * `{:any_nonempty_list, fields}` - any value wrapped in a list is not empty
    * `{:true, field}` - the value is exactly `true`
    * `{:flag, name}` - an earlier flag is `true`
    * `{:fun, fun}` - `fun.(fields)` is truthy
  """

  @type condition ::
          {:positive, String.t()}
          | {:positive_sum, [String.t()]}
          | {:nonempty_list, String.t()}
          | {:nonempty_map, String.t()}
          | {:any_nonempty_map, [String.t()]}
          | {:present, String.t()}
          | {:positive_at, String.t(), String.t()}
          | {:member, String.t(), term()}
          | {:map_except, String.t(), [term()]}
          | {:map_key_prefix, String.t(), String.t()}
          | {:any_present, [String.t()]}
          | {:any_nonempty_list, [String.t()]}
          | {true, String.t()}
          | {:flag, String.t() | atom()}
          | {:fun, (map() -> as_boolean(term()))}

  @type rule ::
          {String.t() | atom(), [condition()]}
          | {String.t() | atom(), [condition()], :true_or_nil}
  @type rules :: [rule()]

  @doc "The flags `rules` evaluate to over `fields`, as a map `name => boolean | nil`."
  @spec evaluate(map(), rules()) :: map()
  def evaluate(fields, rules) do
    Enum.reduce(rules, %{}, fn rule, flags ->
      {name, conditions, mode} = rule(rule)
      holds? = Enum.any?(conditions, &condition?(&1, fields, flags))

      Map.put(
        flags,
        name,
        if(holds?, do: true, else: if(mode == :true_or_nil, do: nil, else: false))
      )
    end)
  end

  @doc "Whether any of `conditions` holds over `fields` (and the `flags` evaluated so far)."
  @spec holds?([condition()], map(), map()) :: boolean()
  def holds?(conditions, fields, flags \\ %{}),
    do: Enum.any?(conditions, &condition?(&1, fields, flags))

  defp rule({name, conditions}), do: {name, conditions, :boolean}
  defp rule({name, conditions, mode}), do: {name, conditions, mode}

  defp condition?({true, field}, fields, _flags), do: fields[field] == true
  defp condition?({:positive, field}, fields, _flags), do: number(fields[field]) > 0

  defp condition?({:positive_sum, names}, fields, _flags),
    do: names |> Enum.map(&number(fields[&1])) |> Enum.sum() > 0

  defp condition?({:nonempty_list, field}, fields, _flags), do: List.wrap(fields[field]) != []
  defp condition?({:nonempty_map, field}, fields, _flags), do: nonempty_map?(fields[field])

  defp condition?({:any_nonempty_map, names}, fields, _flags),
    do: Enum.any?(names, &nonempty_map?(fields[&1]))

  defp condition?({:present, field}, fields, _flags), do: not is_nil(fields[field])

  defp condition?({:positive_at, field, key}, fields, _flags),
    do: Orbital.Lineage.Aggregate.integer(fields[field], key) > 0

  defp condition?({:map_except, field, keys}, fields, _flags),
    do: nonempty_map?(fields[field]) and map_size(Map.drop(fields[field], keys)) > 0

  defp condition?({:map_key_prefix, field, prefix}, fields, _flags),
    do:
      nonempty_map?(fields[field]) and
        Enum.any?(Map.keys(fields[field]), &(is_binary(&1) and String.starts_with?(&1, prefix)))

  defp condition?({:member, field, value}, fields, _flags),
    do: value in List.wrap(fields[field])

  defp condition?({:any_present, names}, fields, _flags),
    do: Enum.any?(names, &present?(fields[&1]))

  defp condition?({:any_nonempty_list, names}, fields, _flags),
    do: Enum.any?(names, &(List.wrap(fields[&1]) != []))

  defp condition?({:flag, name}, _fields, flags), do: Map.get(flags, name) == true
  defp condition?({:fun, fun}, fields, _flags), do: fun.(fields) && true

  defp number(nil), do: 0
  defp number(value) when is_number(value), do: value
  defp number(_value), do: 0

  defp present?(%{} = map), do: map_size(map) > 0
  defp present?(list) when is_list(list), do: list != []
  defp present?(value), do: not is_nil(value)

  defp nonempty_map?(%{} = map), do: map_size(map) > 0
  defp nonempty_map?(_value), do: false
end
