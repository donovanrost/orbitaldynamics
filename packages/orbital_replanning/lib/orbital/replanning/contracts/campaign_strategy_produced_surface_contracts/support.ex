defmodule Orbital.Replanning.Contracts.CampaignStrategyProducedSurfaceContracts.Support do
  @moduledoc """
  Replay rules of `campaign_strategy.v4` for helpers shared by the section modules.
  """

  import Orbital.Artifact.PrimitiveValidation, only: [error: 2]

  def branch_event_unique_values(events, fields) when is_list(events) do
    events
    |> Enum.flat_map(fn event -> Enum.map(fields, &map_field(event, &1)) end)
    |> Enum.flat_map(&List.wrap/1)
    |> Enum.filter(&(is_binary(&1) and &1 != ""))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def branch_event_unique_values(_events, _fields), do: []

  def event_minimum_present(events, field) do
    events
    |> event_numeric_values(field)
    |> case do
      [] -> nil
      values -> Enum.min(values)
    end
  end

  def event_maximum_present(events, field) do
    events
    |> event_numeric_values(field)
    |> case do
      [] -> nil
      values -> Enum.max(values)
    end
  end

  def event_numeric_values(events, field) when is_list(events) do
    events
    |> Enum.map(&(&1 |> map_field(field) |> event_number()))
    |> Enum.filter(&is_number/1)
  end

  def event_numeric_values(_events, _field), do: []

  def event_number(value) when is_integer(value) or is_float(value), do: value

  def event_number(value) when is_binary(value) do
    case Float.parse(value) do
      {number, ""} -> number
      _error -> nil
    end
  end

  def event_number(_value), do: nil

  def branch_id_input?(%{"branch_id" => branch_id}), do: is_binary(branch_id)

  def branch_id_input?(_row), do: false

  def list_length(values) when is_list(values), do: length(values)

  def list_length(_values), do: nil

  def list_maps(values) when is_list(values), do: Enum.filter(values, &is_map/1)

  def list_maps(_values), do: []

  def map_field(%{} = map, field), do: Map.get(map, field)

  def map_field(_value, _field), do: nil

  def map_value(%{} = container, field) do
    case Map.get(container, field) do
      %{} = value -> value
      _value -> %{}
    end
  end

  def validate_optional_copy(issues, path, %{} = container, field, expected, message) do
    if Map.has_key?(container, field) and Map.get(container, field) != expected,
      do: [error(path, message) | issues],
      else: issues
  end

  def validate_optional_copy(issues, _path, _container, _field, _expected, _message),
    do: issues
end
