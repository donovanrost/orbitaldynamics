defmodule Orbital.CampaignEvidence.ActivityIdentity do
  @moduledoc false

  alias Orbital.Artifact.Encoding

  def same_scenario?(left, right), do: left["scenario_id"] == right["scenario_id"]

  @doc "True for a map that carries an activity `id`; validators filter on it before `activity_id/1`."
  def identified?(%{"id" => _id}), do: true
  def identified?(_activity), do: false

  def activity_id(activity) do
    activity
    |> Map.fetch!("id")
    |> Encoding.encode_value()
  end

  def window_id(scenario_id, type, source_id, index) do
    ["window", scenario_id, type, source_id, index]
    |> encoded_segments()
    |> Enum.join(":")
  end

  def activity_id(scenario_id, type, source_id, index) do
    [scenario_id, type, source_id, index]
    |> encoded_segments()
    |> Enum.join("_")
  end

  def ground_station_id(activity) do
    Map.get(activity, "ground_station_id") || Map.get(activity, "station_id") ||
      nested_ground_station_id(activity)
  end

  defp encoded_segments(segments) do
    Enum.map(segments, &Encoding.encode_value/1)
  end

  defp nested_ground_station_id(activity) do
    Enum.find_value(["ground_station", "station", :ground_station, :station], fn station_key ->
      case Map.get(activity, station_key) do
        %{} = station ->
          Enum.find_value(
            ["ground_station_id", "station_id", "id", :ground_station_id, :station_id, :id],
            fn identity_key -> Map.get(station, identity_key) end
          )

        _station ->
          nil
      end
    end)
  end
end
