defmodule OrbitalDynamics.CampaignPlanner.TimelineDiffFieldValues do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  alias OrbitalDynamics.CampaignPlanner.{ScalarValues, ValueEncoding}

  def match_status(planned, realized)
      when planned in [nil, ""] and realized in [nil, ""],
      do: nil

  def match_status(planned, _realized) when planned in [nil, ""],
    do: "realized_only"

  def match_status(_planned, realized) when realized in [nil, ""],
    do: "planned_only"

  def match_status(value, value), do: "matched"
  def match_status(_planned, _realized), do: "mismatch"

  def first_boolean(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&ScalarValues.json_boolean_value(&1))
    |> Enum.find(&is_boolean/1)
  end

  def first_number(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&ScalarValues.numeric_or_nil(&1))
    |> Enum.find(&is_number/1)
  end

  def first_string(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.find(&(is_binary(&1) and &1 != ""))
  end

  def first_stable_id(row, fields) do
    fields
    |> Enum.map(&field_value(row, &1))
    |> Enum.map(&Encoding.encode_value(&1))
    |> Enum.find(&ScalarValues.stable_id_string?(&1))
  end

  def field_value(row, path) when is_list(path), do: get_in(row, path)
  def field_value(row, field), do: row[field]
end
