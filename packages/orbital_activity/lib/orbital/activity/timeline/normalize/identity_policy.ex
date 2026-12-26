defmodule Orbital.Activity.Timeline.Normalize.IdentityPolicy do
  @moduledoc false

  def activity_id(%{"id" => id}), do: Orbital.Artifact.Encoding.encode_scalar(id)

  def timeline_id(activity) do
    activity["timeline_id"] ||
      activity["persistent_id"] ||
      get_in(activity, ["metadata", "timeline_id"]) ||
      get_in(activity, ["metadata", "persistent_id"]) ||
      derived_timeline_id(activity)
  end

  def subject_id(activity) do
    activity["target_id"] ||
      activity["ground_station_id"] ||
      activity["maneuver_id"] ||
      activity["spacecraft_id"] ||
      activity["resource_id"]
  end

  def source_window_id(activity)
      when is_map(activity) and not is_map_key(activity, "source_window") and
             not is_map_key(activity, "source_window_id") and not is_map_key(activity, "metadata"),
      do: nil

  def source_window_id(activity) do
    activity["source_window_id"] ||
      get_in(activity, ["source_window", "id"]) ||
      get_in(activity, ["source_window", "window_id"]) ||
      get_in(activity, ["metadata", "source_window_id"]) ||
      get_in(activity, ["metadata", "source_window", "id"]) ||
      get_in(activity, ["metadata", "source_window", "window_id"])
  end

  def source_window_type(activity)
      when is_map(activity) and not is_map_key(activity, "source_window") and
             not is_map_key(activity, "source_window_type") and
             not is_map_key(activity, "source_window_kind") and
             not is_map_key(activity, "metadata"),
      do: nil

  def source_window_type(activity) do
    activity["source_window_type"] ||
      activity["source_window_kind"] ||
      get_in(activity, ["source_window", "type"]) ||
      get_in(activity, ["source_window", "kind"]) ||
      get_in(activity, ["source_window", "window_type"]) ||
      get_in(activity, ["metadata", "source_window_type"]) ||
      get_in(activity, ["metadata", "source_window_kind"]) ||
      get_in(activity, ["metadata", "source_window", "type"]) ||
      get_in(activity, ["metadata", "source_window", "kind"]) ||
      get_in(activity, ["metadata", "source_window", "window_type"])
  end

  defp derived_timeline_id(activity) do
    [
      "timeline",
      activity["scenario_id"],
      activity["type"],
      subject_id(activity),
      source_window_id(activity) || Orbital.Activity.Timeline.Normalize.activity_start(activity)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&Orbital.Artifact.Encoding.encode_scalar/1)
    |> Enum.join(":")
  end
end
