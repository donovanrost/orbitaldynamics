defmodule Orbital.Lineage.Match do
  @moduledoc """
  Declarative predicates over string-keyed maps (risk rows, events, summaries).

  A spec is one of

    * a map `%{key => matcher}`: every entry must hold;
    * a list of specs: any of them must hold (`[]` never holds);
    * `{:all, [spec]}`, `{:not, spec}`;
    * `{:ref, name}`: the named spec of the `table` passed to `holds?/3`;
    * `{:fun, fun}`: `fun.(map)` is truthy.

  A key is a string, a list of strings (any of the keys' values satisfies the matcher), or
  `{:path, [string]}` (a nested lookup, `nil` when a step is missing).

  Matchers: a literal (`==`), `{:in, values}`, `{:not_in, values}`, `:present` (the key exists, even
  with a `nil` value), `:map` (the value is a map), `{:contains, text}` (a binary containing `text`),
  `{:member, value}` (the value, wrapped in a list, contains `value`), `{:any_prefix, prefix}` (any element of the value, as a string, starts with `prefix`),
  `{:numeric_not_in, values}` (the value read as a number, `nil` when unreadable, is not among `values`;
  integers stay integers, so list both `0` and `0.0` to exclude zero).
  """

  @type spec :: map() | [spec()] | tuple()

  @doc "Whether `spec` holds for `map`; `table` resolves `{:ref, name}`."
  @spec holds?(spec(), term(), map()) :: boolean()
  def holds?(spec, map, table \\ %{})

  def holds?(specs, map, table) when is_list(specs), do: Enum.any?(specs, &holds?(&1, map, table))
  def holds?({:all, specs}, map, table), do: Enum.all?(specs, &holds?(&1, map, table))
  def holds?({:not, spec}, map, table), do: not holds?(spec, map, table)
  def holds?({:ref, name}, map, table), do: holds?(Map.fetch!(table, name), map, table)
  def holds?({:fun, fun}, map, _table), do: fun.(map) && true
  def holds?(%{} = spec, %{} = map, _table), do: Enum.all?(spec, &entry?(&1, map))
  def holds?(%{}, _map, _table), do: false

  defp entry?({{:path, path}, matcher}, map), do: matcher?(matcher, path_value(map, path), true)

  defp entry?({keys, matcher}, map) when is_list(keys),
    do: Enum.any?(keys, &entry?({&1, matcher}, map))

  defp entry?({key, :present}, map), do: Map.has_key?(map, key)
  defp entry?({key, matcher}, map), do: matcher?(matcher, Map.get(map, key), true)

  defp matcher?({:in, values}, value, _present), do: value in values
  defp matcher?({:not_in, values}, value, _present), do: value not in values
  defp matcher?(:map, value, _present), do: is_map(value)

  defp matcher?({:contains, text}, value, _present),
    do: is_binary(value) and String.contains?(value, text)

  defp matcher?({:member, member}, value, _present), do: member in List.wrap(value)

  defp matcher?({:any_prefix, prefix}, value, _present),
    do: value |> List.wrap() |> Enum.any?(&String.starts_with?(to_string(&1), prefix))

  defp matcher?({:numeric_not_in, values}, value, _present), do: number(value) not in values
  defp matcher?(:present, value, _present), do: not is_nil(value)
  defp matcher?(literal, value, _present), do: value == literal

  defp path_value(map, path) do
    Enum.reduce(path, map, fn
      key, %{} = acc -> Map.get(acc, key)
      _key, _acc -> nil
    end)
  end

  defp number(value) when is_integer(value) or is_float(value), do: value

  defp number(value) when is_binary(value) do
    case Float.parse(value) do
      {parsed, ""} -> parsed
      _other -> nil
    end
  end

  defp number(_value), do: nil
end
