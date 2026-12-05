defmodule Orbital.Lineage.Project do
  @moduledoc """
  Projects the summary of an upstream report family into flat, prefixed fields.

  A summary stage records one summary per family (`%{family => summary}`). Later stages
  re-expose its values as flat fields with a family prefix (for example
  `"source_report_link_capacity_row_count"`). Each field is declared as
  `{suffix, operation, source_field}` (or `{field, operation}` when both names agree) and `project/4` builds `prefix <> suffix`.

  Operations:

    * `:field` - the summary value as-is
    * `:count` - the summary count as a non-negative integer, or `nil` when the family is absent
    * `:identity_count` / `:identity_field` - like `:count` / `:field`, but only when the summary
      carries both `"count"` and `"row_count"`
    * `:numeric_sum` / `:numeric_min` - over numeric values, `nil` when none
    * `:merge_count_maps` - integer counts added per key
    * `:merge_string_list_maps` - string lists concatenated per key, de-duplicated
    * `:merge_string_lists` - strings de-duplicated and sorted, `nil` when empty
    * `:merge_nonblank_string_lists` - like `:merge_string_lists`, but also drops values that
      stringify to `""` (such as `[]`)
    * `:merge_numeric_maps` - numeric values added per key; non-numeric values skipped
    * `:merge_string_key_count_maps` - like `:merge_count_maps`, with keys stringified
    * `:merge_numeric_lists` - numbers merged into a sorted, de-duplicated list
    * `:merge_numeric_list_maps` - number lists per key merged into sorted, de-duplicated lists
    * `:merge_string_list_map_fields` / `:merge_nested_string_list_map_fields` - the
      `:merge_string_list_maps` / `:merge_nested_string_list_maps` merge over a list of fields
    * `{:fun, fun}` / `{:mfa, module, function, args}` - `fun.(family_summaries)`, the list of
      the family's summaries (the MFA form can be kept in a module attribute)
    * `:all_families_count` / `:counts_by_family` - the field as a count summed over every family's
      summary / as a `%{family => count}` map without the zero counts (`nil` when empty)
    * `:merge_nested_numeric_maps` / `:merge_nested_string_list_maps` - per outer key, inner
      maps merged as `:merge_numeric_maps` / `:merge_string_list_maps`

  `with_flags/2` adds the boolean flags a family declares over the projected values; see
  `Orbital.Lineage.Flags`.
  """

  alias Orbital.Artifact.Encoding
  alias Orbital.Lineage.Aggregate

  @type operation ::
          :field
          | :count
          | :identity_count
          | :identity_field
          | :numeric_sum
          | :numeric_min
          | :merge_count_maps
          | :merge_string_list_maps
          | :merge_string_lists
          | :merge_nonblank_string_lists
          | :merge_numeric_maps
          | :merge_nested_numeric_maps
          | :merge_nested_string_list_maps
          | :merge_string_key_count_maps
          | :merge_numeric_lists
          | :merge_numeric_list_maps
          | :merge_string_list_map_fields
          | :merge_nested_string_list_map_fields
          | :all_families_count
          | :counts_by_family
          | {:fun, ([map()] -> term())}
          | {:mfa, module(), atom(), [term()]}

  @type spec :: {suffix :: String.t(), operation(), source_field :: String.t()}

  @doc "Builds `prefix <> suffix` fields for `family` from the `summaries` map."
  @spec project(map(), String.t(), String.t(), [spec()]) :: map()
  def project(summaries, family, prefix, specs) do
    Map.new(specs, fn
      {suffix, operation} -> {prefix <> suffix, value(operation, summaries, family, suffix)}
      {suffix, operation, field} -> {prefix <> suffix, value(operation, summaries, family, field)}
    end)
  end

  @doc "Computes one field of `family` with `operation`."
  @spec value(operation(), map(), String.t(), String.t()) :: term()
  def value(:field, summaries, family, field),
    do: summaries |> Map.get(family, %{}) |> Map.get(field)

  def value(:count, summaries, family, field) do
    if Map.has_key?(summaries, family) do
      summaries
      |> field_values(family, field)
      |> merged(:sum_count)
    end
  end

  def value(:identity_count, summaries, family, field) do
    if identity_counts?(summaries, family), do: value(:count, summaries, family, field)
  end

  def value(:identity_field, summaries, family, field) do
    if identity_counts?(summaries, family), do: value(:field, summaries, family, field)
  end

  def value(:numeric_sum, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:sum_number)

  def value(:numeric_min, summaries, family, field) do
    summaries
    |> field_values(family, field)
    |> Enum.map(&Encoding.numeric_or_nil/1)
    |> merged(:min_number)
  end

  def value(:all_families_count, summaries, _family, field),
    do: summaries |> Map.values() |> Enum.map(&Map.get(&1, field)) |> merged(:sum_count)

  def value(:counts_by_family, summaries, _family, field) do
    summaries
    |> Map.new(fn {family, summary} -> {family, Aggregate.count(Map.get(summary, field))} end)
    |> Map.reject(fn {_family, count} -> count == 0 end)
    |> case do
      counts when map_size(counts) == 0 -> nil
      counts -> counts
    end
  end

  def value(:merge_count_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:count_maps)

  def value(:merge_string_list_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:string_lists)

  def value(:merge_numeric_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:numeric_maps)

  def value(:merge_nested_numeric_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:nested_numeric_maps)

  def value(:merge_nested_string_list_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:nested_string_lists)

  # String keys: count maps whose keys are stringified before they are added.
  def value(:merge_string_key_count_maps, summaries, family, field) do
    summaries
    |> field_values(family, field)
    |> Enum.map(fn
      %{} = map -> Map.new(map, fn {key, value} -> {to_string(key), value} end)
      other -> other
    end)
    |> merged(:count_maps)
  end

  def value(:merge_numeric_list_maps, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:numeric_lists)

  def value(:merge_numeric_lists, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:numbers)

  # Over several fields at once: `field` is a list of field names.
  def value(:merge_string_list_map_fields, summaries, family, fields),
    do: summaries |> multi_values(family, fields) |> merged(:string_lists)

  def value(:merge_nested_string_list_map_fields, summaries, family, fields),
    do: summaries |> multi_values(family, fields) |> merged(:nested_string_lists)

  # A function of the family's summaries (`[]` when the family is absent).
  def value({:fun, fun}, summaries, family, _field),
    do: fun.(summaries |> Map.take([family]) |> Map.values())

  def value({:mfa, module, function, args}, summaries, family, _field),
    do: apply(module, function, args ++ [summaries |> Map.take([family]) |> Map.values()])

  def value(:merge_string_lists, summaries, family, field),
    do: summaries |> field_values(family, field) |> merged(:strings)

  def value(:merge_nonblank_string_lists, summaries, family, field) do
    summaries
    |> field_values(family, field)
    |> Enum.flat_map(&List.wrap/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&to_string/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  @doc "`fields` with the flags `rules` evaluate over them (see `Orbital.Lineage.Flags`)."
  @spec with_flags(map(), Orbital.Lineage.Flags.rules()) :: map()
  def with_flags(fields, rules) do
    flags =
      fields
      |> Orbital.Lineage.Flags.evaluate(rules)
      |> Map.filter(fn {name, _value} -> is_binary(name) end)

    Map.merge(fields, flags)
  end

  @doc """
  Copies fields out of one `summary`, each declared as `{field, how}` (or `{output, how, field}`
  when the output name differs from the summary field):

    * `:value` - as-is
    * `:map` / `:list` - as-is, `%{}` / `[]` when missing
    * `:strict_map` - the map, `%{}` when missing or not a map
    * `:nonempty_map` - the map, `nil` when missing or empty
    * `:number` - a float, `nil` when not numeric
    * `:fraction` - a float, `0.0` when not numeric
    * `:integer` - the summary integer (see `integer/2`), `0` when not numeric
    * `:count` - the summary integer, `nil` instead of `0`
  """
  @spec copy(map(), [{String.t(), atom()}]) :: map()
  def copy(summary, specs),
    do:
      Map.new(specs, fn
        {field, how} -> {field, copy_value(how, summary, field)}
        {output, how, field} -> {output, copy_value(how, summary, field)}
      end)

  defp copy_value(:value, summary, field), do: Map.get(summary, field)
  defp copy_value(:map, summary, field), do: Map.get(summary, field, %{})
  defp copy_value(:list, summary, field), do: Map.get(summary, field, [])

  defp copy_value(:strict_map, summary, field) do
    case Map.get(summary, field) do
      %{} = map -> map
      _value -> %{}
    end
  end

  defp copy_value(:nonempty_map, summary, field) do
    case Map.get(summary, field) do
      %{} = map when map_size(map) > 0 -> map
      _value -> nil
    end
  end

  defp copy_value(:number, summary, field), do: Encoding.numeric_or_nil(Map.get(summary, field))
  defp copy_value(:fraction, summary, field), do: copy_value(:number, summary, field) || 0.0
  defp copy_value(:integer, summary, field), do: integer(summary, field)

  defp copy_value(:count, summary, field) do
    case integer(summary, field) do
      0 -> nil
      count -> count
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

  defp merged(values, kind), do: Aggregate.merge(kind, values)

  defp multi_values(summaries, family, fields) do
    summaries
    |> Map.take([family])
    |> Map.values()
    |> Enum.flat_map(fn summary -> Enum.map(fields, &Map.get(summary, &1)) end)
  end

  defp field_values(summaries, family, field) do
    summaries |> Map.take([family]) |> Map.values() |> Enum.map(&Map.get(&1, field))
  end

  defp identity_counts?(summaries, family) do
    case Map.get(summaries, family) do
      %{} = summary ->
        not is_nil(Map.get(summary, "count")) and not is_nil(Map.get(summary, "row_count"))

      _summary ->
        false
    end
  end
end
