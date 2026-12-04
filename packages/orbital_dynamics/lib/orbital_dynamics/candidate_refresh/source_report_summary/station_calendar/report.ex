defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.StationCalendar.Report do
  @moduledoc false
  # Values read from one `station_calendar_report.v1`: its affected contact rows and
  # the stations, availabilities, directions, reservations and capacities they carry.
  # Provider calendar contention groups are read by `StationCalendar.ProviderContention`.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CandidateRefresh.StationAvailability
  alias OrbitalDynamics.CandidateRefresh.StationCapacity
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [merge_count_maps: 1, merge_string_list_maps: 1, sorted_string_values: 1]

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

  @contact_id_fields ["contact_id", "source_contact_id", "candidate_id"]

  # Keys read from a row and then from its source station calendar entry.
  @reserved_by_fields ~w(station_reserved_by station_calendar_reserved_by reserved_by reserved_bys)
  @reservation_id_fields ~w(
    station_reservation_id station_calendar_reservation_id station_calendar_reservation_ids
    reservation_id reservation_ids
  )
  @expires_at_fields ~w(
    station_reservation_expires_at_s station_calendar_reservation_expires_at_s
    reservation_expires_at_s reservation_expires_at
  )

  # Contact ids the report declares in its precedence fields.
  @precedence_contact_id_maps [
    "affected_contact_ids_by_applied_availability",
    "affected_contact_ids_by_overlap_availability",
    "reserved_under_higher_precedence_contact_ids_by_applied_availability",
    "reserved_under_higher_precedence_contact_ids_by_reservation_status",
    "reserved_under_higher_precedence_contact_ids_by_reserved_by"
  ]
  @precedence_contact_id_lists [
    "reserved_under_higher_precedence_contact_ids",
    "unavailable_contact_ids",
    "reserved_overlap_contact_ids",
    "reduced_capacity_contact_ids"
  ]

  # Groupings other than "reserved_by" group a row by the stable ids under this key
  # (written by `annotate_rows/2` for ground station, availability and direction).
  @grouping_fields %{
    "status" => "station_calendar_status",
    "ground_station" => "ground_station_id",
    "availability" => "affected_contact_availability",
    "direction" => "station_calendar_direction"
  }

  def row_count(report),
    do: affected_contact_count(report) + provider_calendar_contention_group_count(report)

  def affected_contact_count(report) do
    case Map.get(report, "affected_contacts") do
      rows when is_list(rows) and rows != [] -> length(rows)
      _rows -> summary_integer(report, "affected_contact_count")
    end
  end

  def provider_calendar_contention_group_count(report),
    do: length(Map.get(report, "provider_calendar_contention_groups", []))

  def reserved_under_higher_precedence_contact_count(report),
    do: summary_integer(report, "reserved_under_higher_precedence_contact_count")

  def affected_contact_ids(reports) do
    reports
    |> Enum.flat_map(fn report ->
      row_ids =
        report
        |> affected_contacts()
        |> Enum.flat_map(&(&1 |> stringify_keys() |> row_values(@contact_id_fields)))

      row_ids ++ precedence_contact_ids(report)
    end)
    |> sorted_string_values()
  end

  def affected_station_calendar_entry_ids(reports),
    do: reports |> row_values_of(&row_entry_ids/1) |> Enum.uniq() |> Enum.sort()

  def affected_station_reservation_ids(reports),
    do: reports |> row_values_of(&row_reservation_ids/1) |> Enum.uniq() |> Enum.sort()

  def reservation_expires_at_s(reports),
    do: reports |> row_values_of(&row_reservation_expires_at_s/1) |> normalize_number_list()

  def capacity_fractions(reports),
    do: reports |> row_values_of(&row_capacity_fractions/1) |> normalize_number_list()

  def reserved_by_counts(report) do
    report
    |> affected_contacts()
    |> Enum.flat_map(&row_reserved_by_values/1)
    |> Counts.normalized_values()
  end

  def direction_counts(report) do
    report
    |> affected_contacts()
    |> Enum.flat_map(&row_directions/1)
    |> Counts.normalized_values()
  end

  def status_counts(report) do
    row_counts =
      report
      |> affected_contacts()
      |> Counts.normalized_rows("station_calendar_status")
      |> Kernel.||(%{})

    merge_count_maps([row_counts, Map.get(report, "applied_availability_counts", %{})])
  end

  def affected_contact_ground_station_counts(report) do
    report
    |> affected_contacts()
    |> rows_with_ground_station_id()
    |> Counts.normalized_rows("ground_station_id")
  end

  def affected_contact_availability_counts(report) do
    row_counts =
      report
      |> affected_contacts()
      |> rows_with_availability()
      |> Counts.normalized_rows("affected_contact_availability")

    merge_count_maps([row_counts, Map.get(report, "applied_availability_counts", %{})])
  end

  @doc """
  Affected contact `identifier` values ("contact_ids", "station_calendar_entry_ids",
  "station_reservation_ids" or "station_capacity_fractions") grouped by `grouping`
  ("reserved_by", "status", "ground_station", "availability" or "direction").
  """
  def grouped_values(report, grouping, identifier) do
    values =
      report
      |> affected_contacts()
      |> annotate_rows(grouping)
      |> values_by(group_fun(grouping), identifier_fun(identifier))

    # Contact ids by status and availability also take the declared applied
    # availability contact ids.
    if identifier == "contact_ids" and grouping in ["status", "availability"] do
      merge_string_list_maps([
        values,
        Map.get(report, "affected_contact_ids_by_applied_availability", %{})
      ])
    else
      values
    end
  end

  # Station values shared with provider contention groups

  def station_directions(station) do
    station = stringify_keys(station)

    [
      Map.get(station, "directions"),
      Map.get(station, "station_calendar_directions"),
      Map.get(station, "direction"),
      get_in(station, ["source_station_calendar_entry", "directions"]),
      get_in(station, ["source_station_calendar_entry", "station_calendar_directions"]),
      get_in(station, ["source_station_calendar_entry", "direction"])
    ]
    |> List.flatten()
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.map(&normalize_direction/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  def nested_station_id(candidate) do
    Enum.find_value(["ground_station", "station"], fn station_key ->
      case Map.get(candidate, station_key) do
        %{} = station ->
          Enum.find_value(["ground_station_id", "station_id", "id"], &Map.get(station, &1))

        _station ->
          nil
      end
    end)
  end

  def normalize_direction(direction) when direction in [nil, ""], do: nil

  def normalize_direction(direction) do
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

  def normalize_number_list(nil), do: nil

  def normalize_number_list(values) when is_list(values) do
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

  def normalize_number_list(value), do: normalize_number_list([value])

  # Rows

  defp affected_contacts(report), do: Map.get(report, "affected_contacts", [])

  # `row_fun` values of every affected contact of `reports`.
  defp row_values_of(reports, row_fun),
    do: Enum.flat_map(reports, &(&1 |> affected_contacts() |> Enum.flat_map(row_fun)))

  defp annotate_rows(rows, "ground_station") do
    Enum.map(rows, fn row ->
      row = stringify_keys(row)

      Map.put(
        row,
        "ground_station_id",
        stable_id_or_nil(row["ground_station_id"] || nested_station_id(row))
      )
    end)
  end

  defp annotate_rows(rows, "availability") do
    Enum.map(rows, fn row ->
      row = stringify_keys(row)
      Map.put(row, "affected_contact_availability", row_availability(row))
    end)
  end

  defp annotate_rows(rows, "direction") do
    Enum.map(rows, fn row ->
      row = stringify_keys(row)
      Map.put(row, "station_calendar_direction", row_directions(row))
    end)
  end

  defp annotate_rows(rows, _grouping), do: rows

  defp rows_with_ground_station_id(rows), do: annotate_rows(rows, "ground_station")
  defp rows_with_availability(rows), do: annotate_rows(rows, "availability")

  defp group_fun("reserved_by"), do: &row_reserved_by_values/1

  defp group_fun(grouping) do
    field = Map.fetch!(@grouping_fields, grouping)

    fn row ->
      row
      |> row_values([field])
      |> Enum.map(&stable_id_or_nil/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
    end
  end

  defp identifier_fun("contact_ids"),
    do: &(&1 |> row_values(@contact_id_fields) |> sorted_string_values())

  defp identifier_fun("station_calendar_entry_ids"), do: &row_entry_ids/1
  defp identifier_fun("station_reservation_ids"), do: &row_reservation_ids/1
  defp identifier_fun("station_capacity_fractions"), do: &row_capacity_fractions/1

  # Each row's identifiers are added under each of its group values.
  defp values_by(rows, group_fun, identifier_fun) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      row = stringify_keys(row)
      ids = identifier_fun.(row)
      group_values = group_fun.(row)

      if ids == [] or group_values == [] do
        acc
      else
        Enum.reduce(group_values, acc, fn group_value, acc ->
          Map.update(acc, group_value, ids, &((&1 ++ ids) |> Enum.uniq() |> Enum.sort()))
        end)
      end
    end)
    |> non_empty_map()
  end

  defp precedence_contact_ids(report) do
    by_key =
      @precedence_contact_id_maps
      |> Enum.map(&Map.get(report, &1, %{}))
      |> Enum.flat_map(fn
        %{} = contact_ids_by_key -> Map.values(contact_ids_by_key)
        _contact_ids_by_key -> []
      end)
      |> List.flatten()

    by_key ++ Enum.flat_map(@precedence_contact_id_lists, &List.wrap(Map.get(report, &1, [])))
  end

  # Row values

  defp row_values(row, fields) do
    fields
    |> Enum.flat_map(&(row |> Map.get(&1) |> List.wrap()))
    |> Enum.map(&ValueEncoding.encode_value/1)
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp row_directions(row), do: row |> stringify_keys() |> station_directions()

  defp row_availability(row) do
    [
      row["station_availability"],
      row["station_calendar_status"],
      row["availability"],
      row["status"]
    ]
    |> Enum.find_value(fn value ->
      value = value |> ValueEncoding.encode_value() |> StationAvailability.normalized_token()
      if value in ["unavailable", "maintenance", "reserved", "reduced_capacity"], do: value
    end)
  end

  defp row_entry_ids(row) do
    {row, source_entry} = row_and_source_entry(row)

    [
      row["station_calendar_entry_id"],
      row["source_station_calendar_entry_id"],
      source_entry["station_calendar_entry_id"],
      source_entry["id"]
    ]
    |> stable_ids()
  end

  defp row_reservation_ids(row),
    do: row |> row_and_entry_values(@reservation_id_fields) |> List.flatten() |> stable_ids()

  defp row_reserved_by_values(row),
    do: row |> row_and_entry_values(@reserved_by_fields) |> List.flatten() |> stable_ids()

  defp row_reservation_expires_at_s(row) do
    row
    |> row_and_entry_values(@expires_at_fields)
    |> List.flatten()
    |> normalize_number_list()
    |> Kernel.||([])
  end

  defp row_capacity_fractions(row) do
    numeric_value = &ValueEncoding.numeric_value/1

    row
    |> stringify_keys()
    |> StationCapacity.candidates(numeric_value)
    |> Enum.map(&StationCapacity.unit_interval(&1, numeric_value))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp row_and_entry_values(row, fields) do
    {row, source_entry} = row_and_source_entry(row)
    Enum.map(fields, &row[&1]) ++ Enum.map(fields, &source_entry[&1])
  end

  defp row_and_source_entry(row) do
    row = stringify_keys(row)
    {row, source_station_calendar_entry(row)}
  end

  defp source_station_calendar_entry(%{} = row) do
    case row["source_station_calendar_entry"] do
      %{} = entry -> stringify_keys(entry)
      _entry -> %{}
    end
  end

  # Normalization

  defp stable_ids(values) do
    values
    |> Enum.map(&stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp summary_integer(%{} = summary, field) do
    case Map.get(summary, field) do
      value when is_integer(value) ->
        value

      value when is_float(value) ->
        trunc(value)

      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {integer, ""} -> integer
          _parse -> 0
        end

      _value ->
        0
    end
  end

  defp summary_integer(_summary, _field), do: 0

  defp stable_id_or_nil(value), do: ValueEncoding.stable_id_or_nil(value)
  defp stringify_keys(value), do: ValueEncoding.stringify_keys(value)

  defp non_empty_map(map) when map_size(map) == 0, do: nil
  defp non_empty_map(map), do: map
end
