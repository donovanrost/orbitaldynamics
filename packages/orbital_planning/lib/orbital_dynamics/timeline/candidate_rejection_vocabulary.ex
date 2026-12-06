defmodule OrbitalDynamics.Timeline.CandidateRejectionVocabulary do
  @moduledoc """
  Declared candidate-rejection reasons plus the station, condition and declared-reason normalization used by candidate rejection reports.
  """

  def locked_overlap?(activity) do
    status =
      activity
      |> first_scalar_string(["schedule_conflict_status", "conflict_status"])
      |> normalized_token()

    status in ["locked_overlap", "overlaps_locked", "conflict_locked", "locked_conflict"]
  end

  def negative_margin?(activity, fields) do
    case first_number(activity, fields) do
      value when is_number(value) -> value < 0.0
      _value -> false
    end
  end

  def contact_too_short?(activity) do
    duration = activity_duration_s(activity)

    minimum =
      first_number(activity, ["minimum_duration_s", "min_duration_s", "required_duration_s"])

    is_number(duration) and is_number(minimum) and duration < minimum
  end

  def policy_blocked?(activity) do
    activity_status(activity) == "blocked_by_policy" or
      activity_approval_status(activity) == "blocked_by_policy"
  end

  def stale_state?(activity) do
    status =
      activity
      |> first_scalar_string(["freshness_status", "state_freshness_status"])
      |> normalized_token()

    status == "stale"
  end

  def model_incompatible?(activity) do
    status =
      activity
      |> first_scalar_string(["model_compatibility_status", "compatibility_status"])
      |> normalized_token()

    status in ["incompatible", "model_incompatible"]
  end

  def quality_gate_failed?(activity) do
    status =
      activity
      |> first_scalar_string([
        "quality_gate_status",
        "schema_validation_status",
        "validation_status"
      ])
      |> normalized_token()

    status in ["fail", "failed", "blocked"]
  end

  defp first_scalar_string(activity, fields) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_scalar_string(activity, fields)
  end

  defp first_number(activity, fields) do
    OrbitalDynamics.Activity.Normalize.FieldValuePolicy.first_number(
      activity,
      fields
    )
  end

  defp activity_duration_s(activity) do
    OrbitalDynamics.Activity.Normalize.TimingPolicy.duration(activity)
  end

  defp activity_status(activity), do: OrbitalDynamics.Activity.Lifecycle.row_status(activity)

  defp activity_approval_status(activity),
    do: OrbitalDynamics.Activity.Lifecycle.row_approval_status(activity)

  def normalized_token(nil), do: nil

  def normalized_token(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
  end

  def declared(activity, candidate_rejection_reasons) do
    values =
      activity
      |> declared_values()
      |> Enum.map(&candidate_rejection_reason(&1, candidate_rejection_reasons))

    if Enum.any?(values, &(&1 == "declared_rejection")) do
      values
    else
      values
    end
  end

  def declared_values(activity) do
    activity
    |> rejection_reason_values([
      "rejection_reason",
      "rejection_reasons",
      "candidate_rejection_reason",
      "candidate_rejection_reasons",
      "why_rejected"
    ])
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp rejection_reason_values(activity, keys) do
    keys
    |> Enum.flat_map(fn key ->
      [Map.get(activity, key), get_in(activity, ["metadata", key])]
    end)
    |> Enum.flat_map(&split_rejection_reason_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp split_rejection_reason_value(values) when is_list(values),
    do: Enum.flat_map(values, &split_rejection_reason_value/1)

  defp split_rejection_reason_value(value) when value in [nil, ""], do: []

  defp split_rejection_reason_value(value) when is_atom(value),
    do: split_rejection_reason_value(Atom.to_string(value))

  defp split_rejection_reason_value(value) when is_binary(value) do
    value
    |> String.split([",", ";", "|"], trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp split_rejection_reason_value(_value), do: []

  defp candidate_rejection_reason(value, candidate_rejection_reasons) do
    normalized =
      value
      |> to_string()
      |> String.trim()
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "_")
      |> String.trim("_")

    aliases = %{
      "access_window_missing" => "no_access_window",
      "no_access" => "no_access_window",
      "target_visibility_missing" => "no_target_visibility_window",
      "no_target_visibility" => "no_target_visibility_window",
      "eclipse" => "eclipse_conflict",
      "low_battery" => "battery_margin_too_low",
      "battery_low" => "battery_margin_too_low",
      "storage_margin_too_low" => "storage_full",
      "fuel_low" => "fuel_margin_too_low",
      "payload_not_available" => "payload_unavailable",
      "antenna_not_available" => "antenna_unavailable",
      "station_not_available" => "station_unavailable",
      "reserved_station" => "station_reserved",
      "reduced_station_capacity" => "station_capacity_reduced",
      "short_contact" => "contact_too_short",
      "locked_overlap" => "overlaps_locked_timeline_item",
      "activity_overlap_locked" => "overlaps_locked_timeline_item",
      "authority_missing" => "command_authority_missing",
      "blocked_by_policy" => "policy_blocked",
      "policy" => "policy_blocked",
      "state_stale" => "stale_state",
      "incompatible_model" => "model_incompatible",
      "schema_validation_failed" => "quality_gate_failed"
    }

    canonical = Map.get(aliases, normalized, normalized)

    if canonical in candidate_rejection_reasons do
      canonical
    else
      "declared_rejection"
    end
  end

  @candidate_rejection_station_capacity_fraction_fields ~w(
    capacity_fraction
    station_capacity_fraction
    capacity_pack_capacity_fraction
  )

  def capacity_fraction_fields,
    do: @candidate_rejection_station_capacity_fraction_fields

  def station_unavailable?(activity) do
    status =
      activity
      |> candidate_rejection_station_status([
        "station_availability",
        "station_calendar_status",
        "availability",
        "status"
      ])
      |> normalized_token()

    status in ["unavailable", "not_available", "closed", "outage"]
  end

  def station_reserved?(activity) do
    status =
      activity
      |> candidate_rejection_station_status([
        "station_availability",
        "station_reservation_match_status",
        "station_calendar_status",
        "availability",
        "status",
        "reservation_status"
      ])
      |> normalized_token()

    status in ["reserved", "reservation_hold", "hold", "held", "matched_reserved"]
  end

  def station_capacity_reduced?(activity) do
    status =
      activity
      |> candidate_rejection_station_status([
        "station_availability",
        "station_calendar_status",
        "availability",
        "status"
      ])
      |> normalized_token()

    capacity_fraction = candidate_rejection_station_capacity_fraction(activity)

    status in ["reduced_capacity", "degraded_capacity"] or
      (is_number(capacity_fraction) and capacity_fraction >= 0.0 and capacity_fraction < 1.0)
  end

  defp candidate_rejection_station_status(activity, fields) do
    first_scalar_string(activity, fields) ||
      source_station_status(activity["source_station_calendar_entry"], fields) ||
      source_station_status(activity["source_station_calendar_overlaps"], fields)
  end

  defp source_station_status(sources, fields) when is_list(sources),
    do: Enum.find_value(sources, &source_station_status(&1, fields))

  defp source_station_status(%{} = source, fields), do: first_scalar_string(source, fields)

  defp source_station_status(_source, _fields), do: nil

  defp candidate_rejection_station_capacity_fraction(activity) do
    first_number(activity, @candidate_rejection_station_capacity_fraction_fields) ||
      source_station_capacity_fraction(activity["source_station_calendar_entry"]) ||
      source_station_capacity_fraction(activity["source_station_calendar_overlaps"])
  end

  defp source_station_capacity_fraction(sources) when is_list(sources),
    do: Enum.find_value(sources, &source_station_capacity_fraction/1)

  defp source_station_capacity_fraction(%{} = source),
    do: first_number(source, @candidate_rejection_station_capacity_fraction_fields)

  defp source_station_capacity_fraction(_source), do: nil
end
