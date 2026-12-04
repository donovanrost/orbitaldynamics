defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.StationReservation.Report do
  @moduledoc false
  # Values read from one `station_reservation_report.v1`: its affected-contact and
  # provider-contention rows, the reservations, owners, expirations and directions
  # they carry, and the reservation hold import readiness the report records.
  # Explicit report fields are used when rows do not provide a value.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  @contact_id_fields ["contact_id", "source_contact_id", "candidate_id"]

  @reservation_id_fields [
    "station_reservation_id",
    "station_calendar_reservation_ids",
    "reservation_id",
    "reservation_ids"
  ]

  @expiration_fields [
    "station_reservation_expires_at_s",
    "station_calendar_reservation_expires_at_s",
    "reservation_expires_at_s",
    "reservation_expires_at"
  ]

  @match_status_fields ["station_reservation_match_status"]

  @status_fields [
    "station_reservation_status",
    "station_calendar_reservation_statuses",
    "reservation_status",
    "reservation_statuses"
  ]

  @reserved_by_fields [
    "station_reserved_by",
    "station_calendar_reserved_by",
    "reserved_by",
    "reserved_bys"
  ]

  # Hold import readiness values, keyed by report field: whether rows give value
  # counts, reservation ids or contact ids, and the row fields they are grouped by.
  @hold_import_values %{
    "reservation_hold_import_status_counts" =>
      {:counts, ["station_reservation_hold_import_status"]},
    "required_import_action_counts" =>
      {:counts, ["required_operator_action", "required_import_action"]},
    "reservation_hold_ids_by_import_status" => {:ids, ["station_reservation_hold_import_status"]},
    "reservation_hold_ids_by_required_import_action" =>
      {:ids, ["required_operator_action", "required_import_action"]},
    "reservation_hold_contact_ids_by_import_status" =>
      {:contact_ids, ["station_reservation_hold_import_status"]}
  }

  @hold_models [
    "preserved_station_reservation_hold_summary",
    "preserved_station_reservation_hold_import_readiness_summary"
  ]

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

  # Counts

  def row_count(report),
    do: affected_contact_count(report) + provider_calendar_contention_group_count(report)

  def affected_contact_count(report), do: length(Map.get(report, "affected_contacts", []))

  def provider_calendar_contention_group_count(report),
    do: length(Map.get(report, "provider_calendar_contention_groups", []))

  def review_count(report) do
    report
    |> report_rows()
    |> Enum.count(fn row ->
      row = stringify_keys(row)

      non_empty?(row["required_operator_action"]) or
        non_empty?(row["station_reservation_match_status"]) or
        non_empty?(row["provider_calendar_contention_status"])
    end)
  end

  def evidence_count(report), do: report |> report_rows() |> Enum.count(&evidence_row?/1)

  def expiration_evidence_count(report),
    do: report |> report_rows() |> Enum.count(&expiration_evidence_row?/1)

  def import_readiness_status_counts(report),
    do: report |> Map.get("import_readiness_status") |> single_value_count()

  def import_classification_counts(report),
    do: report |> Map.get("import_classification") |> single_value_count()

  # Reservations, owners and expirations

  def ids(reports) do
    reports
    |> Enum.flat_map(&report_row_values(&1, @reservation_id_fields))
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      ids -> ids
    end
  end

  def affected_contact_ids(reports) do
    reports
    |> Enum.flat_map(fn report ->
      report
      |> affected_contacts()
      |> Enum.flat_map(&(&1 |> stringify_keys() |> row_values(@contact_id_fields)))
    end)
    |> sorted_string_values()
  end

  def expires_at_s(reports) do
    reports
    |> Enum.flat_map(&report_row_values(&1, @expiration_fields))
    |> normalize_number_list()
  end

  def match_status_counts(report),
    do:
      report |> affected_contacts() |> Counts.normalized_rows("station_reservation_match_status")

  def status_counts(report),
    do: report |> report_row_values(@status_fields) |> Counts.encoded_values()

  def reserved_by_counts(report),
    do: report |> report_row_values(@reserved_by_fields) |> Counts.encoded_values()

  def ids_by_match_status(report),
    do: report |> affected_contacts() |> ids_by_values(@match_status_fields)

  def ids_by_status(report), do: report |> report_rows() |> ids_by_values(@status_fields)

  def ids_by_reserved_by(report),
    do: report |> report_rows() |> ids_by_values(@reserved_by_fields)

  def contact_ids_by_match_status(report),
    do: report |> affected_contacts() |> contact_ids_by_values(@match_status_fields)

  def contact_ids_by_status(report),
    do: report |> affected_contacts() |> contact_ids_by_values(@status_fields)

  def contact_ids_by_reserved_by(report),
    do: report |> affected_contacts() |> contact_ids_by_values(@reserved_by_fields)

  # Directions

  def direction_counts(report) do
    case direction_contact_pairs(report) do
      [] -> report |> Map.get("direction_counts") |> normalize_direction_count_map()
      pairs -> grouped_id_counts(pairs)
    end
  end

  def contact_ids_by_direction(report) do
    case direction_contact_pairs(report) do
      [] -> report |> Map.get("contact_ids_by_direction") |> map_value_lists()
      pairs -> grouped_ids(pairs)
    end
  end

  def hold_ids_by_direction(report) do
    case hold_direction_ids(report, &row_reservation_ids/1) do
      nil -> report |> Map.get("reservation_hold_ids_by_direction") |> map_value_lists()
      values -> values
    end
  end

  def hold_contact_ids_by_direction(report) do
    case hold_direction_ids(report, &row_contact_ids/1) do
      nil -> report |> Map.get("reservation_hold_contact_ids_by_direction") |> map_value_lists()
      values -> values
    end
  end

  # Hold import readiness

  # A `@hold_import_values` field: read from the rows of an import readiness
  # report, otherwise the report's own field.
  def hold_import_value(report, field) do
    {kind, row_fields} = Map.fetch!(@hold_import_values, field)

    case hold_import_row_value(report, kind, row_fields) do
      nil -> Map.get(report, field)
      value -> value
    end
  end

  defp hold_import_row_value(report, kind, fields) do
    if hold_import_readiness_report?(report) do
      rows = report_rows(report)

      case kind do
        :counts ->
          rows
          |> Enum.flat_map(&(&1 |> stringify_keys() |> row_values(fields)))
          |> Counts.encoded_values()

        :ids ->
          ids_by_values(rows, fields)

        :contact_ids ->
          contact_ids_by_values(rows, fields)
      end
    end
  end

  defp hold_import_readiness_report?(report) do
    report = stringify_keys(report)

    report["model"] == "preserved_station_reservation_hold_import_readiness_summary" or
      Map.has_key?(report, "reservation_hold_import_status_counts") or
      Map.has_key?(report, "required_import_action_counts") or
      Map.has_key?(report, "import_readiness_status") or
      Map.has_key?(report, "import_classification")
  end

  defp hold_replay_report?(report) do
    report = stringify_keys(report)
    report["model"] in @hold_models or hold_import_readiness_report?(report)
  end

  # Rows

  defp affected_contacts(report), do: Map.get(report, "affected_contacts", [])

  defp report_rows(report),
    do: affected_contacts(report) ++ Map.get(report, "provider_calendar_contention_groups", [])

  defp report_row_values(report, fields) do
    report
    |> report_rows()
    |> Enum.flat_map(&(&1 |> stringify_keys() |> row_values(fields)))
  end

  defp row_values(row, fields) do
    fields
    |> Enum.flat_map(&(row |> Map.get(&1) |> List.wrap()))
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp evidence_row?(row) do
    row
    |> stringify_keys()
    |> row_values(@reservation_id_fields)
    |> Enum.any?(&non_empty?/1)
  end

  defp expiration_evidence_row?(row) do
    row
    |> stringify_keys()
    |> row_values(@expiration_fields)
    |> Enum.any?(&(&1 not in [nil, ""]))
  end

  defp contact_ids_by_values(rows, grouping_fields) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      row = stringify_keys(row)
      contact_ids = row |> row_values(@contact_id_fields) |> sorted_string_values()
      merge_ids_by_values(acc, group_values(row, grouping_fields), contact_ids)
    end)
    |> non_empty_map()
  end

  defp ids_by_values(rows, grouping_fields) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      row = stringify_keys(row)

      reservation_ids =
        row
        |> row_values(@reservation_id_fields)
        |> Enum.map(&stable_id_or_nil/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()
        |> Enum.sort()

      merge_ids_by_values(acc, group_values(row, grouping_fields), reservation_ids)
    end)
    |> non_empty_map()
  end

  defp group_values(row, grouping_fields) do
    row
    |> row_values(grouping_fields)
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp merge_ids_by_values(acc, group_values, ids) when group_values == [] or ids == [], do: acc

  defp merge_ids_by_values(acc, group_values, ids) do
    Enum.reduce(group_values, acc, fn group_value, acc ->
      Map.update(acc, group_value, ids, &((&1 ++ ids) |> Enum.uniq() |> Enum.sort()))
    end)
  end

  # Direction rows are read through `EncodedValue.stringify_keys/1`, which keeps
  # keyword lists as lists where ValueEncoding turns them into maps, so a
  # tuple-valued contact field still yields its elements as contact ids.

  defp direction_contact_pairs(report) do
    report
    |> affected_contacts()
    |> Enum.flat_map(fn row ->
      row = EncodedValue.stringify_keys(row)
      direction_pairs(row_directions(row), row_contact_ids(row))
    end)
    |> Enum.uniq()
  end

  defp hold_direction_ids(report, ids_fun) do
    if hold_replay_report?(report) do
      report
      |> report_rows()
      |> Enum.flat_map(fn row ->
        row = EncodedValue.stringify_keys(row)
        direction_pairs(row_directions(row), ids_fun.(row))
      end)
      |> Enum.uniq()
      |> grouped_ids()
    end
  end

  defp direction_pairs(directions, ids) do
    for direction <- directions,
        id <- ids,
        direction not in [nil, ""],
        id not in [nil, ""],
        do: {direction, id}
  end

  defp row_directions(row) do
    [
      station_directions(row),
      row["contact_direction"],
      row["activity_direction"],
      row["contact_type"],
      row["type"],
      row["activity_type"],
      get_in(row, ["activity_context", "direction"]),
      get_in(row, ["activity_context", "type"]),
      get_in(row, ["activity_context", "activity_type"]),
      get_in(row, ["source_contact", "direction"]),
      get_in(row, ["source_contact", "type"]),
      get_in(row, ["source_contact", "activity_type"]),
      get_in(row, ["contact", "direction"]),
      get_in(row, ["contact", "type"]),
      get_in(row, ["contact", "activity_type"]),
      get_in(row, ["source_contact_candidate", "direction"]),
      get_in(row, ["source_contact_candidate", "type"]),
      get_in(row, ["source_contact_candidate", "activity_type"]),
      get_in(row, ["contact_candidate", "direction"]),
      get_in(row, ["contact_candidate", "type"]),
      get_in(row, ["contact_candidate", "activity_type"])
    ]
    |> List.flatten()
    |> sorted_directions()
  end

  defp station_directions(row) do
    [
      Map.get(row, "directions"),
      Map.get(row, "station_calendar_directions"),
      Map.get(row, "direction"),
      get_in(row, ["source_station_calendar_entry", "directions"]),
      get_in(row, ["source_station_calendar_entry", "station_calendar_directions"]),
      get_in(row, ["source_station_calendar_entry", "direction"])
    ]
    |> List.flatten()
    |> Enum.map(&EncodedValue.value/1)
    |> sorted_directions()
  end

  defp sorted_directions(values) do
    values
    |> Enum.map(&normalize_direction/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp row_contact_ids(row) do
    [
      row["contact_id"],
      row["source_contact_id"],
      row["candidate_id"],
      row["activity_id"],
      get_in(row, ["activity_context", "id"]),
      get_in(row, ["activity_context", "activity_id"]),
      row["source_contact"],
      row["contact"],
      row["source_contact_candidate"],
      row["contact_candidate"]
    ]
    |> List.flatten()
    |> Enum.map(&contact_id/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp contact_id(%{} = contact) do
    [
      contact["contact_id"],
      contact["source_contact_id"],
      contact["candidate_id"],
      contact["id"],
      contact["activity_id"],
      get_in(contact, ["activity_context", "id"]),
      get_in(contact, ["activity_context", "activity_id"])
    ]
    |> Enum.find_value(&stable_id_or_nil/1)
  end

  defp contact_id(value), do: stable_id_or_nil(value)

  defp row_reservation_ids(row) do
    row
    |> row_values(@reservation_id_fields)
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  # Value maps

  defp grouped_ids(pairs) do
    pairs
    |> Enum.reject(fn {key, value} -> key in [nil, ""] or value in [nil, ""] end)
    |> Enum.group_by(fn {key, _value} -> to_string(key) end, fn {_key, value} -> value end)
    |> Map.new(fn {key, values} -> {key, sorted_string_values(values)} end)
    |> non_empty_map()
  end

  defp grouped_id_counts(pairs) do
    case grouped_ids(pairs) do
      nil -> nil
      ids_by_key -> Map.new(ids_by_key, fn {key, ids} -> {key, length(ids)} end)
    end
  end

  defp map_value_lists(%{} = value_map) do
    value_map
    |> Enum.map(fn {key, values} ->
      values = values |> List.wrap() |> sorted_string_values()
      {ValueEncoding.encode_value(key), values}
    end)
    |> Map.new()
    |> non_empty_map()
  end

  defp map_value_lists(_value), do: nil

  defp normalize_direction_count_map(%{} = counts) do
    counts
    |> Enum.reduce(%{}, fn {direction, count}, acc ->
      case {normalize_direction(direction), ValueEncoding.numeric_value(count)} do
        {nil, _count} -> acc
        {_direction, nil} -> acc
        {direction, count} -> Map.update(acc, direction, trunc(count), &(&1 + trunc(count)))
      end
    end)
    |> non_empty_map()
  end

  defp normalize_direction_count_map(_counts), do: nil

  # Normalization

  defp single_value_count(value) do
    case ValueEncoding.normalized_token(value) do
      value when value in [nil, ""] -> nil
      value -> %{value => 1}
    end
  end

  defp sorted_string_values(values) when is_list(values) do
    values
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp normalize_number_list(values) do
    values
    |> List.flatten()
    |> Enum.map(&ValueEncoding.numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      numbers -> numbers
    end
  end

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

  defp non_empty?(value) when value in [nil, ""], do: false
  defp non_empty?([]), do: false
  defp non_empty?(_value), do: true

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map

  defp stable_id_or_nil(value), do: ValueEncoding.stable_id_or_nil(value)
  defp stringify_keys(value), do: ValueEncoding.stringify_keys(value)
end
