defmodule Orbital.CampaignEvidence.Families.ContactIntent.Summary.DirectionRouting do
  @moduledoc false
  # Routes per direction: the contacts that want it, the capacity pack demand recorded
  # against it, and both again per ground station.

  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common.NumericValue

  def build(
        direction_counts,
        contact_ids,
        required_capacity,
        capacity_contact_ids,
        contact_ids_by_station,
        required_capacity_by_station,
        capacity_contact_ids_by_station
      ) do
    inputs = %{
      direction_counts: direction_counts || %{},
      contact_ids: map_value_lists(contact_ids) || %{},
      required_capacity: numeric_map(required_capacity) || %{},
      capacity_contact_ids: map_value_lists(capacity_contact_ids) || %{},
      contact_ids_by_station: nested_map_value_lists(contact_ids_by_station) || %{},
      required_capacity_by_station: nested_numeric_map(required_capacity_by_station) || %{},
      capacity_contact_ids_by_station:
        nested_map_value_lists(capacity_contact_ids_by_station) || %{}
    }

    [
      inputs.direction_counts,
      inputs.contact_ids,
      inputs.required_capacity,
      inputs.capacity_contact_ids,
      inputs.contact_ids_by_station,
      inputs.required_capacity_by_station,
      inputs.capacity_contact_ids_by_station
    ]
    |> Enum.map(&Map.keys/1)
    |> List.flatten()
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> Map.new(&{&1, route(&1, inputs)})
    |> non_empty_map()
  end

  defp route(direction, inputs) do
    contact_ids_by_station = Map.get(inputs.contact_ids_by_station, direction, %{})

    %{
      "contact_count" => Map.get(inputs.direction_counts, direction),
      "contact_ids" => Map.get(inputs.contact_ids, direction, []),
      "capacity_pack_required_capacity_fraction" => Map.get(inputs.required_capacity, direction),
      "capacity_pack_contact_ids" => Map.get(inputs.capacity_contact_ids, direction, []),
      "ground_station_ids" => contact_ids_by_station |> Map.keys() |> Enum.sort(),
      "contact_ids_by_ground_station" => contact_ids_by_station,
      "capacity_pack_required_capacity_fraction_by_ground_station" =>
        Map.get(inputs.required_capacity_by_station, direction, %{}),
      "capacity_pack_contact_ids_by_ground_station" =>
        Map.get(inputs.capacity_contact_ids_by_station, direction, %{})
    }
    |> Enum.reject(fn
      {"capacity_pack_contact_ids", []} -> false
      {_key, value} when value in [nil, %{}, []] -> true
      _entry -> false
    end)
    |> Map.new()
  end

  # Sorted, de-duplicated encoded values per key; keys without values are dropped.
  def map_value_lists(%{} = value_map), do: value_lists(value_map)
  def map_value_lists(_value_map), do: nil

  # Inner values are read without checking they are maps, so a malformed inner value
  # raises as it always has.
  def nested_map_value_lists(%{} = value_map), do: nested(value_map, &value_lists/1)
  def nested_map_value_lists(_value_map), do: nil

  defp value_lists(value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_encoded_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp sorted_encoded_values(values) do
    values
    |> Enum.map(&EncodedValue.value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp numeric_map(%{} = value_map), do: numeric_values(value_map)
  defp numeric_map(_value_map), do: nil

  defp nested_numeric_map(%{} = value_map), do: nested(value_map, &numeric_values/1)
  defp nested_numeric_map(_value_map), do: nil

  defp numeric_values(value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, value}, acc ->
      case NumericValue.value(value) do
        value when is_number(value) -> Map.put(acc, to_string(key), value)
        _value -> acc
      end
    end)
    |> non_empty_map()
  end

  defp nested(value_map, inner_values) do
    value_map
    |> Enum.reduce(%{}, fn {outer_key, inner_map}, acc ->
      case inner_values.(inner_map) do
        nil -> acc
        values -> Map.put(acc, to_string(outer_key), values)
      end
    end)
    |> non_empty_map()
  end

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
