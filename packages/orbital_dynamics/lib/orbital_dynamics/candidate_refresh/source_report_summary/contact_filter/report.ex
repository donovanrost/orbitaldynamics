defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactFilter.Report do
  @moduledoc false
  # Values read from one `contact_filter_report.v1`: suppressed candidate rows,
  # their contacts, directions and suppression reasons, and the ground-station
  # suppression they imply. Explicit report fields are used when rows are absent.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @stable_id_pattern ~r/^[A-Za-z0-9][A-Za-z0-9._:@-]*$/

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

  # Station suppression is grouped by these row keys ...
  @station_groupings [
    {"ground_station", &__MODULE__.ground_station_id/1},
    {"availability", &__MODULE__.row_availability/1},
    {"status", &__MODULE__.row_status/1}
  ]

  # ... and these identifiers are collected per group.
  @station_identifiers [
    {"contact_ids", &__MODULE__.row_contact_id/1},
    {"station_calendar_entry_ids", &__MODULE__.station_calendar_entry_id/1},
    {"station_calendar_provider_entry_ids", &__MODULE__.station_calendar_provider_entry_id/1},
    {"station_reservation_ids", &__MODULE__.station_reservation_id/1}
  ]

  def station_groupings, do: @station_groupings
  def station_identifiers, do: @station_identifiers

  def row_count(report), do: suppressed_candidate_count(report)

  def suppressed_candidate_count(report) do
    case numeric_report_count(report, "suppressed_candidate_count") do
      0 -> report |> suppressed_candidate_rows() |> length()
      count -> count
    end
  end

  def invalid_contact_input_count(report) do
    case numeric_report_count(report, "invalid_contact_input_count") do
      0 -> report |> suppressed_candidate_rows() |> Enum.count(&invalid_input_row?/1)
      count -> count
    end
  end

  def invalid_contact_input_ids(report) do
    explicit_ids = report |> Map.get("invalid_contact_input_ids") |> List.wrap()

    row_ids =
      report
      |> suppressed_candidate_rows()
      |> Enum.filter(&invalid_input_row?/1)
      |> Enum.map(&row_contact_id/1)

    sorted_string_values(explicit_ids ++ row_ids) || []
  end

  def suppressed_reason_counts(report) do
    report
    |> suppressed_candidate_rows()
    |> Counts.normalized_rows("suppressed_reason")
    |> Kernel.||(%{})
  end

  def contact_ids_by_suppressed_reason(report) do
    case pairs(report, &row_reason/1) do
      [] -> report |> Map.get("contact_ids_by_suppressed_reason") |> map_value_lists()
      pairs -> grouped_ids(pairs)
    end
  end

  def direction_counts(report) do
    case pairs(report, &row_direction/1) do
      [] -> report |> Map.get("direction_counts") |> normalize_direction_count_map()
      pairs -> pairs |> grouped_ids() |> id_counts()
    end
  end

  def contact_ids_by_direction(report) do
    case pairs(report, &row_direction/1) do
      [] -> report |> Map.get("contact_ids_by_direction") |> map_value_lists()
      pairs -> grouped_ids(pairs)
    end
  end

  def station_suppression_count(report), do: report |> station_suppression_rows() |> length()

  @doc "Counts of station-suppressed rows per value of `grouping`."
  def station_suppression_counts(report, grouping) do
    report
    |> station_suppression_rows()
    |> Enum.map(grouping)
    |> Counts.normalized_values()
  end

  @doc "Identifiers of station-suppressed rows, grouped by `grouping`."
  def station_suppression_ids(report, grouping, identifier) do
    report
    |> station_suppression_rows()
    |> Enum.reduce(%{}, fn row, acc ->
      key = grouping.(row)
      id = identifier.(row)

      if key in [nil, ""] or id in [nil, ""] do
        acc
      else
        Map.update(acc, key, [id], &(([id] ++ &1) |> Enum.uniq() |> Enum.sort()))
      end
    end)
    |> non_empty_map()
  end

  # Row values

  def ground_station_id(row),
    do: stable_id_or_nil(row["ground_station_id"] || nested_station_id(row))

  def row_availability(row) do
    case row_station_state(row) do
      %{"availability" => availability} -> availability
      _state -> nil
    end
  end

  def row_status(row) do
    case row_station_state(row) do
      %{"status" => status} -> status
      _state -> nil
    end
  end

  def row_contact_id(row) do
    [
      row["contact_id"],
      row["id"],
      row["candidate_id"],
      row["source_contact_id"],
      row["source_candidate_id"],
      get_in(row, ["activity_context", "contact_id"]),
      get_in(row, ["activity_context", "id"]),
      get_in(row, ["source_contact_candidate", "contact_id"]),
      get_in(row, ["source_contact_candidate", "id"]),
      get_in(row, ["contact_candidate", "contact_id"]),
      get_in(row, ["contact_candidate", "id"])
    ]
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  def station_calendar_entry_id(row) do
    source_contact = source_contact_with(row, &(&1["station_calendar_entry_id"] || &1["id"]))

    stable_id_or_nil(row["station_calendar_entry_id"]) ||
      stable_id_or_nil(
        get_in(row, ["source_station_calendar_entry", "station_calendar_entry_id"])
      ) ||
      stable_id_or_nil(get_in(row, ["source_station_calendar_entry", "id"])) ||
      stable_id_or_nil(source_contact && source_contact["station_calendar_entry_id"])
  end

  def station_calendar_provider_entry_id(row) do
    source_contact =
      source_contact_with(
        row,
        &(&1["station_calendar_provider_entry_id"] || &1["provider_entry_id"])
      )

    stable_id_or_nil(row["station_calendar_provider_entry_id"] || row["provider_entry_id"]) ||
      stable_id_or_nil(
        get_in(row, ["station_calendar_entry", "station_calendar_provider_entry_id"])
      ) ||
      stable_id_or_nil(get_in(row, ["station_calendar_entry", "provider_entry_id"])) ||
      stable_id_or_nil(
        get_in(row, ["source_station_calendar_entry", "station_calendar_provider_entry_id"])
      ) ||
      stable_id_or_nil(get_in(row, ["source_station_calendar_entry", "provider_entry_id"])) ||
      stable_id_or_nil(
        source_contact &&
          (source_contact["station_calendar_provider_entry_id"] ||
             source_contact["provider_entry_id"])
      )
  end

  def station_reservation_id(row) do
    source_contact =
      source_contact_with(row, &(&1["station_reservation_id"] || &1["reservation_id"]))

    stable_id_or_nil(row["station_reservation_id"] || row["reservation_id"]) ||
      stable_id_or_nil(get_in(row, ["source_station_calendar_entry", "station_reservation_id"])) ||
      stable_id_or_nil(get_in(row, ["source_station_calendar_entry", "reservation_id"])) ||
      stable_id_or_nil(
        source_contact &&
          (source_contact["station_reservation_id"] || source_contact["reservation_id"])
      )
  end

  defp suppressed_candidate_rows(report) do
    report
    |> Map.get("suppressed_candidates", [])
    |> Enum.map(&ValueEncoding.stringify_keys/1)
  end

  defp station_suppression_rows(report) do
    report
    |> suppressed_candidate_rows()
    |> Enum.filter(&(row_station_state(&1) != nil))
  end

  defp invalid_input_row?(row) do
    row = ValueEncoding.stringify_keys(row)

    row["invalid_contact_input"] == true or
      row["suppressed_reason"] == "invalid_contact_input" or
      row["required_operator_action"] == "review_invalid_contact_filter_input" or
      row["action"] == "review_invalid_contact_filter_input"
  end

  defp row_station_state(row) do
    case normalized_token(Map.get(row, "suppressed_reason")) do
      "ground_station_unavailable" ->
        %{"availability" => "unavailable", "status" => "unavailable"}

      "ground_station_reserved" ->
        %{"availability" => "reserved", "status" => "reserved"}

      "ground_station_capacity_zero" ->
        %{"availability" => "reduced_capacity", "capacity_fraction" => 0.0}

      _reason ->
        nil
    end
  end

  defp nested_station_id(candidate) do
    Enum.find_value(["ground_station", "station"], fn station_key ->
      case Map.get(candidate, station_key) do
        %{} = station ->
          Enum.find_value(["ground_station_id", "station_id", "id"], &Map.get(station, &1))

        _station ->
          nil
      end
    end)
  end

  # {key, contact_id} pairs from each suppressed row and the source contacts it
  # carries; a source contact without its own key or id inherits the row's.
  defp pairs(report, key_fun) do
    report
    |> suppressed_candidate_rows()
    |> Enum.flat_map(fn row ->
      row_key = key_fun.(row)
      row_contact_id = row_contact_id(row)

      row
      |> source_contact_values()
      |> Kernel.++([row])
      |> Enum.map(&{key_fun.(&1) || row_key, row_contact_id(&1) || row_contact_id})
      |> Enum.reject(fn {key, contact_id} -> key in [nil, ""] or contact_id in [nil, ""] end)
      |> Enum.uniq()
    end)
  end

  defp row_reason(row), do: normalized_token(row["suppressed_reason"])

  defp row_direction(row) do
    [
      row["direction"],
      row["type"],
      get_in(row, ["activity_context", "direction"]),
      get_in(row, ["source_activity_context", "direction"]),
      get_in(row, ["source_contact_candidate", "direction"]),
      get_in(row, ["source_contact_candidate", "activity_context", "direction"]),
      get_in(row, ["contact_candidate", "direction"]),
      get_in(row, ["contact_candidate", "activity_context", "direction"])
    ]
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
  end

  defp source_contact_values(row) do
    [
      row["source_contact_candidate"],
      row["source_contact_candidates"],
      row["source_candidate"],
      row["contact_candidate"],
      row["source_contact"],
      row["source_contacts"],
      row["contact"]
    ]
    |> Enum.flat_map(&List.wrap/1)
    |> List.flatten()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&ValueEncoding.stringify_keys/1)
  end

  defp source_contact_with(row, selector) do
    row
    |> source_contact_values()
    |> Enum.find(&(stable_id_or_nil(selector.(&1)) not in [nil, ""]))
  end

  # Value maps

  defp grouped_ids(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_string_values(values)} end)
    |> non_empty_map()
  end

  defp id_counts(nil), do: nil
  defp id_counts(ids_by_key), do: Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)

  defp map_value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        nil -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  defp map_value_lists(_value), do: nil

  defp normalize_direction_count_map(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {normalize_direction(direction), numeric_value(count)} do
        {nil, _count} -> acc
        {_direction, nil} -> acc
        {direction, count} -> Map.update(acc, direction, trunc(count), &(&1 + trunc(count)))
      end
    end)
    |> non_empty_map()
  end

  defp normalize_direction_count_map(_counts), do: nil

  defp sorted_string_values(values) do
    values
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.map(&to_string/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  defp numeric_report_count(report, field), do: numeric_value(Map.get(report, field)) || 0

  defp numeric_value(value), do: ValueEncoding.numeric_value(value)

  defp non_empty_map(nil), do: nil
  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  # Normalization

  defp stable_id_or_nil(nil), do: nil
  defp stable_id_or_nil("nil"), do: nil
  defp stable_id_or_nil(value) when is_binary(value), do: if(stable_id?(value), do: value)

  defp stable_id_or_nil(value) when is_atom(value),
    do: value |> Atom.to_string() |> stable_id_or_nil()

  defp stable_id_or_nil(value) when is_integer(value),
    do: value |> Integer.to_string() |> stable_id_or_nil()

  defp stable_id_or_nil(_value), do: nil

  defp stable_id?("nil"), do: false
  defp stable_id?(value) when is_binary(value), do: Regex.match?(@stable_id_pattern, value)

  defp normalize_direction(direction) when direction in [nil, ""], do: nil

  defp normalize_direction(direction) do
    direction
    |> ValueEncoding.encode_value()
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      token when is_map_key(@direction_aliases, token) -> Map.fetch!(@direction_aliases, token)
      "nil" -> nil
      "" -> nil
      value -> value
    end
  end

  defp normalized_token(value) do
    case ValueEncoding.encode_value(value) do
      nil ->
        nil

      value ->
        value
        |> String.trim()
        |> String.downcase()
        |> String.replace(~r/[\s-]+/, "_")
        |> String.trim("_")
    end
  end
end
