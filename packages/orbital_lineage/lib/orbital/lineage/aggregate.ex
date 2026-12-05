defmodule Orbital.Lineage.Aggregate do
  @moduledoc """
  The merge operations of the lineage engine: how the values several reports carry for one
  field are combined into one summary value.

  Every merge takes the list of per-report values and returns the combined value, or `nil`
  when nothing was contributed, so a summary can drop empty fields with `compact_map/1`.

  | kind | per-report value | merged value |
  |---|---|---|
  | `:sum_count` | a number | the sum of the non-negative counts (`0` when none) |
  | `:sum_count_or_nil` | a number | like `:sum_count`, `nil` instead of `0` |
  | `:sum_number` | a number | the sum of the numeric values, `nil` when none |
  | `:min_number` | a number | the smallest numeric value, `nil` when none |
  | `:count_maps` | `%{key => integer}` | counts added per key |
  | `:numeric_maps` | `%{key => number}` | numbers added per key (non-numeric skipped) |
  | `:nested_numeric_maps` | `%{outer => numeric map}` | `:numeric_maps` per outer key |
  | `:strings` | list of values | sorted, de-duplicated non-blank strings |
  | `:string_lists` | `%{key => list}` | lists concatenated per key, de-duplicated |
  | `:nested_string_lists` | `%{outer => string list map}` | `:string_lists` per outer key |
  | `:numeric_lists` | `%{key => list}` | sorted, de-duplicated numbers per key |
  | `:numbers` | list of numbers | sorted, de-duplicated numbers |

  `fields/2` applies a declared list of `{field, kind, reader}` entries to a list of items. A
  `reader` is a function of the item, or one of the shorthands for a report map:

    * `"key"`: the item's value under `key`;
    * `{:token, key}`: the token counts (`token_frequencies/1`) of the item's `key` value;
    * `{:rows, key}`: the `key` values of the item's rows (maps under `"rows"`);
    * `{:rows_token, key}`: the token counts of the `key` values of the item's rows;
    * `{:tokens, key | fun}`: the token counts of the values (a list or a single value) of the
      item's `key`, or of what `fun` returns for the item.
  """

  alias Orbital.Artifact.Encoding

  @type kind ::
          :sum_count
          | :sum_count_or_nil
          | :sum_number
          | :min_number
          | :count_maps
          | :numeric_maps
          | :nested_numeric_maps
          | :strings
          | :string_lists
          | :nested_string_lists
          | :numeric_lists
          | :numbers

  @doc """
  Applies each `{field, kind, reader}` to `items`: `reader` is called for every item and the
  results are merged by `kind`. Fields that merge to `nil` are dropped.
  """
  @spec fields([term()], [{String.t(), kind(), (term() -> term()) | String.t() | tuple()}]) ::
          map()
  def fields(items, specs) do
    specs
    |> Map.new(fn {field, kind, reader} ->
      {field, merge(kind, Enum.map(items, &read(&1, reader)))}
    end)
    |> Encoding.compact_map()
  end

  @doc """
  Field specs for a table of `{kind, field | {field, source}}` entries, where `kinds` maps each
  table kind to `{merge kind, reader(item, source)}`: a family declares which fields a report
  carries, and once, how each kind of field is read and merged.
  """
  @spec table([{atom(), String.t() | {String.t(), String.t()}}], %{
          atom() => {term(), (term(), String.t() -> term())}
        }) :: [{String.t(), term(), (term() -> term())}]
  def table(entries, kinds) do
    Enum.map(entries, fn {kind, spec} ->
      {field, source} = if is_tuple(spec), do: spec, else: {spec, spec}
      {merge, reader} = Map.fetch!(kinds, kind)
      {field, merge, &reader.(&1, source)}
    end)
  end

  defp read(item, reader) when is_function(reader, 1), do: reader.(item)
  defp read(item, key) when is_binary(key), do: Map.get(item, key)
  defp read(item, {:token, key}), do: token_frequencies([Map.get(item, key)])
  defp read(item, {:rows, key}), do: item |> rows() |> Enum.map(&Map.get(&1, key))
  defp read(item, {:rows_token, key}), do: item |> read({:rows, key}) |> token_frequencies()
  defp read(item, {:tokens, fun}) when is_function(fun, 1), do: item |> fun.() |> tokens()
  defp read(item, {:tokens, key}), do: item |> Map.get(key) |> tokens()

  defp tokens(values), do: values |> List.wrap() |> token_frequencies()

  defp rows(item) do
    item |> Map.get("rows", []) |> List.wrap() |> Enum.filter(&is_map/1)
  end

  @doc """
  Merges `values` by `kind` (see the module documentation). `{:or_empty, kind}` merges by
  `kind` and gives an empty list (for the list kinds) or map instead of `nil`.
  """
  @spec merge(kind() | {:or_empty, kind()}, [term()]) :: term()
  def merge({:or_empty, kind}, values) do
    merge(kind, values) || if(kind in [:strings, :numbers], do: [], else: %{})
  end

  def merge(:sum_count, values), do: values |> Enum.map(&count/1) |> Enum.sum()

  def merge(:sum_count_or_nil, values) do
    case merge(:sum_count, values) do
      0 -> nil
      count -> count
    end
  end

  def merge(:sum_number, values), do: values |> numbers() |> sum()
  def merge(:min_number, values), do: values |> Enum.reject(&is_nil/1) |> Enum.min(fn -> nil end)
  def merge(:count_maps, values), do: count_maps(values)
  def merge(:numeric_maps, values), do: numeric_maps(values)
  def merge(:nested_numeric_maps, values), do: nested(values, &numeric_maps/1)
  def merge(:strings, values), do: strings(values)
  def merge(:string_lists, values), do: string_lists(values)
  def merge(:nested_string_lists, values), do: nested(values, &string_lists/1)
  def merge(:numeric_lists, values), do: numeric_lists(values)
  def merge(:numbers, values), do: number_list(values)

  @doc "A value as a non-negative integer count (`ceil/1` of a positive number, else `0`)."
  @spec count(term()) :: non_neg_integer()
  def count(value) do
    case Encoding.numeric_or_nil(value) do
      number when is_number(number) and number > 0 -> ceil(number)
      _other -> 0
    end
  end

  @doc "The integer a summary field holds (floats truncated, integer strings parsed), `0` otherwise."
  @spec integer(term(), String.t()) :: integer()
  def integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  def integer(_summary, _field), do: 0

  @doc "Counts per key added across the maps (non-integer collisions keep the first value)."
  @spec count_maps([map() | nil]) :: map() | nil
  def count_maps(maps) do
    maps
    |> present()
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, value}, acc ->
        Map.update(acc, key, value, fn
          current when is_integer(current) and is_integer(value) -> current + value
          current -> current
        end)
      end)
    end)
    |> non_empty()
  end

  @doc "Numeric values per key added across the maps; non-numeric values are skipped."
  @spec numeric_maps([map() | nil]) :: map() | nil
  def numeric_maps(maps) do
    maps
    |> present()
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, value}, acc ->
        case Encoding.numeric_or_nil(value) do
          number when is_number(number) -> Map.update(acc, key, number, &(&1 + number))
          _other -> acc
        end
      end)
    end)
    |> non_empty()
  end

  @doc "Sorted, de-duplicated, non-blank strings of the flattened lists, `nil` when none."
  @spec strings([term()]) :: [String.t()] | nil
  def strings(lists) do
    lists
    |> Enum.flat_map(&List.wrap/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  @doc "Lists concatenated per key and de-duplicated (non-list values count as empty lists)."
  @spec string_lists([map() | nil]) :: map() | nil
  def string_lists(maps) do
    maps
    |> present()
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, values}, acc ->
        values =
          values
          |> list_or_empty()
          |> Enum.reject(&(&1 in [nil, ""]))
          |> Enum.map(&to_string/1)

        Map.update(acc, to_string(key), values, &Enum.uniq(&1 ++ values))
      end)
    end)
    |> non_empty()
  end

  @doc "Numeric lists per key, flattened, sorted and de-duplicated; keys without numbers are dropped."
  @spec numeric_lists([map() | nil]) :: map() | nil
  def numeric_lists(maps) do
    maps
    |> present()
    |> Enum.reduce(%{}, fn map, acc ->
      Enum.reduce(map, acc, fn {key, values}, acc ->
        case number_list(values) do
          nil -> acc
          numbers -> Map.update(acc, to_string(key), numbers, &((&1 ++ numbers) |> uniq_sort()))
        end
      end)
    end)
    |> non_empty()
  end

  @doc "Sorted, de-duplicated numbers of a (nested) list, `nil` when none."
  @spec number_list(term()) :: [number()] | nil
  def number_list(nil), do: nil

  def number_list(values) when is_list(values) do
    case values |> List.flatten() |> numbers() |> uniq_sort() do
      [] -> nil
      numbers -> numbers
    end
  end

  def number_list(value), do: number_list([value])

  @doc """
  Merges nested maps (`%{outer => inner map}`): the inner maps of each outer key are merged
  with `inner_merge`. Non-map inner values are skipped.
  """
  @spec nested([map() | nil], ([map() | nil] -> map() | nil)) :: map() | nil
  def nested(nested_maps, inner_merge) when is_function(inner_merge, 1) do
    nested_maps
    |> present()
    |> Enum.reduce(%{}, fn nested_map, acc ->
      Enum.reduce(nested_map, acc, fn
        {outer_key, %{} = inner_map}, acc ->
          outer_key = to_string(outer_key)

          case inner_merge.([Map.get(acc, outer_key, %{}), inner_map]) do
            nil -> acc
            merged -> Map.put(acc, outer_key, merged)
          end

        _entry, acc ->
          acc
      end)
    end)
    |> non_empty()
  end

  @doc "Counts of the values (as encoded strings), `nil` and `\"\"` ignored; `nil` when none."
  @spec frequencies([term()]) :: map() | nil
  def frequencies(values) do
    values
    |> Enum.map(&Encoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty()
  end

  @doc "Like `frequencies/1`, on trimmed, downcased, snake_cased tokens."
  @spec token_frequencies([term()]) :: map() | nil
  def token_frequencies(values) do
    values
    |> Enum.map(&token/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.frequencies()
    |> non_empty()
  end

  @doc "A value trimmed, downcased and snake_cased (`nil` stays `nil`)."
  @spec token(term()) :: String.t() | nil
  def token(value) do
    case Encoding.encode_value(value) do
      nil ->
        nil

      value ->
        value
        |> to_string()
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end

  defp numbers(values) do
    values |> Enum.map(&Encoding.numeric_or_nil/1) |> Enum.filter(&is_number/1)
  end

  defp sum([]), do: nil
  defp sum(values), do: Enum.sum(values)

  defp uniq_sort(values), do: values |> Enum.uniq() |> Enum.sort()
  defp present(maps), do: Enum.reject(maps, &(&1 in [nil, %{}]))
  defp list_or_empty(values) when is_list(values), do: values
  defp list_or_empty(_values), do: []
  defp non_empty(map) when map_size(map) == 0, do: nil
  defp non_empty(map), do: map
end
