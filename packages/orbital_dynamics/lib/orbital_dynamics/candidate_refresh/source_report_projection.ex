defmodule OrbitalDynamics.CandidateRefresh.SourceReportProjection do
  @moduledoc """
  Projects a source-report family's summary into prefixed candidate-refresh fields.

  A candidate refresh records summaries of the upstream reports it was built
  from, keyed by family (for example `"provider_counteroffer_report"`). Replay
  and source-report summaries re-expose those values as flat, prefixed fields.
  Each field is declared as `{suffix, operation, source_field}`:

    * `:field` - the summary value as-is
    * `:count` - the summary count as a non-negative integer, or `nil` when the
      family is absent
    * `:identity_count` / `:identity_field` - like `:count` / `:field`, but only
      when the summary carries both `"count"` and `"row_count"`
    * `:numeric_sum` / `:numeric_min` - over numeric values, `nil` when none
    * `:merge_count_maps` - integer counts added per key
    * `:merge_string_list_maps` - string lists concatenated per key, de-duplicated
    * `:merge_string_lists` - strings de-duplicated and sorted, `nil` when empty
  """

  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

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

  @type spec :: {suffix :: String.t(), operation(), source_field :: String.t()}

  @doc "Builds `prefix <> suffix` fields for `family` from `source_reports`."
  @spec project(map(), String.t(), String.t(), [spec()]) :: map()
  def project(source_reports, family, prefix, specs) do
    Map.new(specs, fn {suffix, operation, field} ->
      {prefix <> suffix, value(operation, source_reports, family, field)}
    end)
  end

  @doc "Computes one field of `family` with `operation`."
  def value(:field, source_reports, family, field),
    do: source_reports |> Map.get(family, %{}) |> Map.get(field)

  def value(:count, source_reports, family, field) do
    if Map.has_key?(source_reports, family) do
      source_reports
      |> reports(family)
      |> Enum.map(&(numeric_value(Map.get(&1, field)) || 0))
      |> Enum.sum()
      |> report_count()
    end
  end

  def value(:identity_count, source_reports, family, field) do
    if identity_counts?(source_reports, family), do: value(:count, source_reports, family, field)
  end

  def value(:identity_field, source_reports, family, field) do
    if identity_counts?(source_reports, family), do: value(:field, source_reports, family, field)
  end

  def value(:numeric_sum, source_reports, family, field) do
    source_reports
    |> field_values(family, field)
    |> Enum.map(&numeric_value/1)
    |> Enum.filter(&is_number/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  def value(:numeric_min, source_reports, family, field) do
    source_reports
    |> field_values(family, field)
    |> Enum.map(&numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  def value(:merge_count_maps, source_reports, family, field) do
    source_reports
    |> field_values(family, field)
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn count_map, acc ->
      Enum.reduce(count_map, acc, fn {key, value}, acc ->
        Map.update(acc, key, value, fn
          current when is_integer(current) and is_integer(value) -> current + value
          current -> current
        end)
      end)
    end)
    |> non_empty_map()
  end

  def value(:merge_string_list_maps, source_reports, family, field) do
    source_reports
    |> field_values(family, field)
    |> Enum.reject(&(&1 in [nil, %{}]))
    |> Enum.reduce(%{}, fn list_map, acc ->
      Enum.reduce(list_map, acc, fn {key, values}, acc ->
        values =
          values
          |> list_value()
          |> Enum.reject(&(&1 in [nil, ""]))
          |> Enum.map(&to_string/1)

        Map.update(acc, to_string(key), values, &Enum.uniq(&1 ++ values))
      end)
    end)
    |> non_empty_map()
  end

  def value(:merge_string_lists, source_reports, family, field) do
    source_reports
    |> field_values(family, field)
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

  defp reports(source_reports, family), do: source_reports |> Map.take([family]) |> Map.values()

  defp field_values(source_reports, family, field),
    do: source_reports |> reports(family) |> Enum.map(&Map.get(&1, field))

  defp identity_counts?(source_reports, family) do
    case Map.get(source_reports, family) do
      %{} = summary ->
        not is_nil(Map.get(summary, "count")) and not is_nil(Map.get(summary, "row_count"))

      _summary ->
        false
    end
  end

  defp report_count(value) do
    case numeric_value(value) do
      value when is_number(value) and value > 0 -> ceil(value)
      _value -> 0
    end
  end

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
