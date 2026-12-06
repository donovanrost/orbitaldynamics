defmodule Orbital.Contacts.GroundNetwork.StationCalendar.ProviderCounterofferDerivations do
  @moduledoc """
  Row-derived values shared by the provider-counteroffer report and summary specs.

  The summaries repeat facts the rows already carry; their `semantic_checks/2` compare each
  repeated value with the one derived here.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [expect_field_equals: 6]

  alias Orbital.Artifact.CollectionAggregation

  @doc "Rows that are maps (the spec already guarantees the list shape)."
  def rows(artifact, field), do: artifact |> Map.get(field, []) |> Enum.filter(&is_map/1)

  @doc "Appends an issue for each `{field, expected}` whose artifact value differs."
  def expect_all(issues, path, artifact, expectations) do
    Enum.reduce(expectations, issues, fn
      {field, expected, message}, acc ->
        expect_field_equals(acc, path, artifact, field, expected, message)

      {field, expected}, acc ->
        expect_field_equals(
          acc,
          path,
          artifact,
          field,
          expected,
          "must equal row-derived #{field}"
        )
    end)
  end

  def frequency_map(rows, field), do: CollectionAggregation.frequency_map(rows, field)

  def numeric_value_count(rows, field), do: length(numeric_values(rows, field))
  def numeric_value_sum(rows, field), do: rows |> numeric_values(field) |> Enum.sum()

  def numeric_value_min(rows, field),
    do: rows |> numeric_values(field) |> Enum.min(fn -> nil end)

  def numeric_rows(rows, field), do: Enum.filter(rows, &is_number(Map.get(&1, field)))

  def timing_shift_rows(rows) do
    Enum.filter(rows, fn row ->
      Enum.any?(
        [
          row["provider_counteroffer_start_delta_s"],
          row["provider_counteroffer_end_delta_s"],
          row["provider_counteroffer_duration_delta_s"]
        ],
        &(is_number(&1) and &1 != 0.0)
      )
    end)
  end

  def ids(rows), do: stable_ids(rows, "provider_counteroffer_id")

  def stable_ids(rows, field) do
    rows
    |> Enum.map(&Map.get(&1, field))
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def ids_by(rows, field) do
    rows
    |> Enum.group_by(&Map.get(&1, field), &Map.get(&1, "provider_counteroffer_id"))
    |> Enum.reject(fn {key, _ids} -> is_nil(key) end)
    |> Map.new(fn {key, ids} ->
      {key, ids |> Enum.filter(&is_binary/1) |> Enum.uniq() |> Enum.sort()}
    end)
  end

  def status_count(rows, field, status), do: Enum.count(rows, &(Map.get(&1, field) == status))

  defp numeric_values(rows, field) do
    rows |> Enum.map(&Map.get(&1, field)) |> Enum.filter(&is_number/1)
  end
end
