defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactIntent.Report do
  @moduledoc false
  # Reads values out of one contact intent input: a raw `contact_intent.v1` intent, or a
  # compact `contact_intent_summary.v1` summary.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NumericValue
  alias OrbitalDynamics.CandidateRefresh.StationAvailability
  alias OrbitalDynamics.CandidateRefresh.StationCapacity
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding
  alias OrbitalDynamics.Communications.ContactIntent, as: CommunicationsContactIntent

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

  ## Raw contact intents

  # The {direction, contact id} each intent routes, for the intents that name both.
  def direction_contact_pairs(intents) do
    intents
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> Enum.map(&{direction(&1), contact_id(&1)})
    |> Enum.reject(fn {direction, contact_id} ->
      direction in [nil, ""] or contact_id in [nil, ""]
    end)
  end

  defp direction(intent) do
    [
      intent["direction"],
      intent["activity_type"],
      intent["type"],
      get_in(intent, ["activity_context", "direction"]),
      get_in(intent, ["source_activity", "direction"]),
      get_in(intent, ["source_activity", "activity_context", "direction"])
    ]
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp contact_id(intent) do
    [
      intent["id"],
      intent["contact_id"],
      intent["activity_id"],
      intent["source_contact_id"],
      get_in(intent, ["activity_context", "contact_id"]),
      get_in(intent, ["activity_context", "id"]),
      get_in(intent, ["source_activity", "id"]),
      get_in(intent, ["source_activity", "contact_id"])
    ]
    |> Enum.map(&ValueEncoding.stable_id_or_nil/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> EncodedValue.value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when token in ["nil", ""] -> nil
      token -> Map.get(@direction_aliases, token, token)
    end
  end

  # The station calendar state an intent reports when its station is unavailable,
  # reserved or without capacity; nil otherwise.
  def station_state(%{} = intent) do
    availability =
      [
        intent["station_availability"],
        intent["station_calendar_status"],
        intent["availability"],
        intent["status"]
      ]
      |> Enum.find_value(&unavailable_or_reserved/1)

    capacity_fraction = StationCapacity.fraction(intent, &NumericValue.value/1)

    cond do
      availability in ["unavailable", "maintenance"] ->
        %{"availability" => "unavailable", "status" => "unavailable"}

      availability == "reserved" ->
        %{"availability" => "reserved", "status" => "reserved"}

      is_number(capacity_fraction) and capacity_fraction <= 0.0 ->
        %{"availability" => "reduced_capacity", "capacity_fraction" => 0.0}

      true ->
        nil
    end
  end

  def station_state(_intent), do: nil

  defp unavailable_or_reserved(value) do
    normalized = value |> EncodedValue.value() |> StationAvailability.normalized_token()
    if normalized in ["unavailable", "maintenance", "reserved"], do: normalized
  end

  # Shared by raw intents and compact summaries.
  def trust_boundary(input) do
    Map.get(input, "trust_boundary") ||
      get_in(input, ["provenance", "trust_boundary"]) ||
      get_in(input, ["metadata", "trust_boundary"])
  end

  ## Compact contact intent summaries

  # String-keyed summary; one that still carries its intent rows is re-summarized from
  # them, keeping its provenance and source.
  def normalize_summary(%{} = summary) do
    summary = EncodedValue.stringify_keys(summary)

    summary
    |> Map.get("rows", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&EncodedValue.stringify_keys/1)
    |> case do
      [] ->
        summary

      rows ->
        rows
        |> CommunicationsContactIntent.summary()
        |> Map.merge(Map.take(summary, ["provenance", "source"]))
    end
  end

  def normalize_summary(summary), do: summary
end
