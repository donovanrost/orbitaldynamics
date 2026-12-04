defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactContention.DirectionRouting.ConflictGroupDirections.ContactPairs do
  @moduledoc false
  # Reads the {direction, contact id} pairs out of a contact contention report's
  # conflict groups.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @direction_aliases %{
    "cmd" => "command",
    "commanding" => "command",
    "commands" => "command",
    "sband_command" => "command",
    "s_band_command" => "command",
    "uplink" => "uplink",
    "up" => "uplink",
    "up_link" => "uplink",
    "dl" => "downlink",
    "down" => "downlink",
    "downlinking" => "downlink",
    "downlink" => "downlink",
    "down_link" => "downlink",
    "tracking" => "tracking",
    "track" => "tracking",
    "track_ing" => "tracking",
    "tracking_pass" => "tracking",
    "health" => "health_check",
    "health_check" => "health_check",
    "healthcheck" => "health_check",
    "health_check_window" => "health_check",
    "contact" => "contact"
  }

  # Directions that do not route a contact on their own.
  @unrouted_directions [nil, "", "mixed", "contact"]

  def direction_contact_pairs(report) do
    report
    |> Map.get("conflict_groups", [])
    |> Enum.flat_map(&group_pairs/1)
  end

  def normalize_direction(direction) when direction in [nil, ""], do: nil

  def normalize_direction(direction) do
    direction
    |> EncodedValue.value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@direction_aliases, token) -> Map.fetch!(@direction_aliases, token)
      token when token in ["nil", ""] -> nil
      token -> token
    end
  end

  # The group's source contact candidates, or else each of its contacts in each of its
  # directions.
  defp group_pairs(group) do
    group = EncodedValue.stringify_keys(group)

    group
    |> Map.get("source_contact_candidates", [])
    |> List.wrap()
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> case do
      [] -> fallback_pairs(group)
      contacts -> Enum.map(contacts, &contact_pair(&1, group))
    end
    |> Enum.reject(fn {direction, contact_id} ->
      direction in [nil, ""] or contact_id in [nil, ""]
    end)
    |> Enum.uniq()
  end

  defp fallback_pairs(group) do
    for direction <- group_directions(group), contact_id <- group_contact_ids(group) do
      {direction, contact_id}
    end
  end

  defp group_directions(group) do
    [group["directions"], group["direction"]]
    |> List.flatten()
    |> Enum.map(&normalize_direction/1)
    |> Enum.reject(&(&1 in @unrouted_directions))
    |> Enum.uniq()
  end

  defp group_contact_ids(group) do
    group
    |> Map.get("contact_ids", [])
    |> List.wrap()
    |> List.flatten()
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
  end

  defp contact_pair(contact, group) do
    direction =
      [
        contact["direction"],
        contact["type"],
        get_in(contact, ["activity_context", "direction"]),
        group["direction"]
      ]
      |> Enum.map(&normalize_direction/1)
      |> Enum.find(&(&1 not in @unrouted_directions))

    contact_id =
      [
        contact["contact_id"],
        contact["id"],
        contact["activity_id"],
        get_in(contact, ["activity_context", "contact_id"]),
        get_in(contact, ["activity_context", "id"])
      ]
      |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
      |> Enum.find(&(&1 not in [nil, ""]))

    {direction, contact_id}
  end
end
