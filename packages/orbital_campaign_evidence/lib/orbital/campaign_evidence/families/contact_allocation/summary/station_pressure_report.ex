defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary.StationPressureReport do
  @moduledoc false
  # Values read from one `contact_allocation_report.v2` about ground station pressure:
  # the rows that overlap station calendar entries, reservations or outages, grouped by
  # station, availability, calendar precedence, status and direction. Explicit report
  # fields are used when the report has no such rows.

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Summary.Report
  alias Orbital.CampaignEvidence.Families.ContactIntent.Summary, as: ContactIntent
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2]

  import Report,
    only: [
      group_key: 2,
      grouped_counts: 1,
      grouped_ids: 1,
      id_map_counts: 1,
      map_value_lists: 1,
      non_empty_map: 1,
      sorted_values: 1,
      summary_contact_id: 1,
      summary_direction: 1
    ]

  @ground_station_fields [
    "station_pressure_contact_ids_by_ground_station_id",
    "station_pressure_contact_ids_by_ground_station"
  ]

  # Fallback for the contact count: {id lists, flat id maps, nested id maps}.
  @contact_id_fields {["station_pressure_contact_ids"],
                      [
                        "station_pressure_contact_ids_by_ground_station_id",
                        "station_pressure_contact_ids_by_ground_station",
                        "station_pressure_contact_ids_by_availability",
                        "station_pressure_contact_ids_by_precedence_availability",
                        "station_pressure_contact_ids_by_precedence_rank",
                        "station_pressure_contact_ids_by_status",
                        "station_pressure_contact_ids_by_direction"
                      ],
                      [
                        "station_pressure_contact_ids_by_direction_and_ground_station_id",
                        "station_pressure_contact_ids_by_direction_and_ground_station"
                      ]}

  # Contacts

  def contact_count(report) do
    case rows(report) do
      [] -> fallback_contact_count(report)
      rows -> contact_id_count(rows)
    end
  end

  def contact_ids(report),
    do: report |> rows() |> Report.contact_ids(report, "station_pressure_contact_ids")

  def review_contact_count(report) do
    case rows(report) do
      [] -> fallback_review_contact_count(report)
      rows -> rows |> Enum.filter(&Report.review_row?/1) |> contact_id_count()
    end
  end

  def review_contact_ids(report) do
    case rows(report) do
      [] ->
        report
        |> Map.get("station_pressure_review_contact_ids", [])
        |> List.wrap()
        |> sorted_values()

      rows ->
        rows
        |> Enum.filter(&Report.review_row?/1)
        |> Enum.map(&summary_contact_id/1)
        |> sorted_values()
    end
  end

  # Ground stations and availability

  def ground_station_counts(report) do
    case rows(report) do
      [] -> report |> ground_station_contact_ids() |> id_map_counts()
      rows -> Counts.normalized_rows(rows, "ground_station_id")
    end
  end

  def contact_ids_by_ground_station(report) do
    case rows(report) do
      [] -> ground_station_contact_ids(report)
      rows -> grouped_contact_ids(rows, "ground_station_id")
    end
  end

  def availability_counts(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_availability") |> id_map_counts()
      rows -> rows |> availability_pairs() |> grouped_counts()
    end
  end

  def contact_ids_by_availability(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_availability") |> map_value_lists()
      rows -> rows |> availability_pairs() |> grouped_ids()
    end
  end

  # Calendar precedence and status

  def precedence_availability_counts(report) do
    case rows(report) do
      [] ->
        report
        |> Map.get("station_pressure_contact_ids_by_precedence_availability")
        |> id_map_counts()

      rows ->
        Counts.normalized_rows(rows, "station_calendar_precedence_availability")
    end
  end

  def contact_ids_by_precedence_availability(report) do
    case rows(report) do
      [] ->
        report
        |> Map.get("station_pressure_contact_ids_by_precedence_availability")
        |> map_value_lists()

      rows ->
        grouped_contact_ids(rows, "station_calendar_precedence_availability")
    end
  end

  def precedence_rank_counts(report) do
    case rows(report) do
      [] ->
        report |> Map.get("station_pressure_contact_ids_by_precedence_rank") |> id_map_counts()

      rows ->
        rows
        |> Enum.map(&rank_string/1)
        |> Counts.normalized_rows("station_calendar_precedence_rank")
    end
  end

  def contact_ids_by_precedence_rank(report) do
    case rows(report) do
      [] ->
        report |> Map.get("station_pressure_contact_ids_by_precedence_rank") |> map_value_lists()

      rows ->
        rows
        |> Enum.map(fn row ->
          row = rank_string(row)
          {group_key(row, "station_calendar_precedence_rank"), summary_contact_id(row)}
        end)
        |> grouped_ids()
    end
  end

  def status_counts(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_status") |> id_map_counts()
      rows -> Counts.normalized_rows(rows, "station_calendar_status")
    end
  end

  def contact_ids_by_status(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_status") |> map_value_lists()
      rows -> grouped_contact_ids(rows, "station_calendar_status")
    end
  end

  # Directions

  def direction_counts(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_direction") |> id_map_counts()
      rows -> rows |> direction_pairs() |> grouped_counts()
    end
  end

  def contact_ids_by_direction(report) do
    case rows(report) do
      [] -> report |> Map.get("station_pressure_contact_ids_by_direction") |> map_value_lists()
      rows -> rows |> direction_pairs() |> grouped_ids()
    end
  end

  def contact_ids_by_direction_and_station(report) do
    case rows(report) do
      [] ->
        Enum.find_value(
          [
            "station_pressure_contact_ids_by_direction_and_ground_station",
            "station_pressure_contact_ids_by_direction_and_ground_station_id"
          ],
          &(report |> Map.get(&1) |> Report.nested_map_value_lists())
        )

      rows ->
        Report.contact_ids_by_direction_and_station(rows)
    end
  end

  # Rows

  defp rows(report), do: report |> Report.rows() |> Enum.filter(&station_pressure?/1)

  defp station_pressure?(row) do
    pressure_value?(row["station_calendar_overlap_count"]) or
      pressure_value?(row["station_calendar_overlap_availabilities"]) or
      pressure_value?(row["station_calendar_entry_id"]) or
      pressure_value?(row["station_reservation_match_status"]) or
      pressure_value?(row["station_calendar_precedence_rank"]) or
      pressure_value?(row["station_calendar_precedence_availability"]) or
      source_pressure_values(row) != []
  end

  defp pressure_value?(nil), do: false
  defp pressure_value?([]), do: false
  defp pressure_value?(value) when is_number(value), do: value > 0
  defp pressure_value?(value) when is_binary(value), do: value != ""
  defp pressure_value?(_value), do: true

  defp source_pressure_values(row) do
    (source_availabilities(row["source_station_calendar_entry"]) ++
       source_availabilities(row["source_station_calendar_overlaps"]) ++
       [reason_availability(row["allocation_reason"])])
    |> Enum.map(&status_token/1)
    |> Enum.filter(&(&1 in ["unavailable", "maintenance", "reserved", "reduced_capacity"]))
    |> Enum.uniq()
  end

  defp availability_pairs(rows) do
    Enum.flat_map(rows, fn row ->
      row |> availability_values() |> Enum.map(&{&1, summary_contact_id(row)})
    end)
  end

  defp availability_values(row) do
    direct_values =
      row
      |> Map.take(["station_availability", "availability", "station_calendar_status"])
      |> Map.values()
      |> Kernel.++([reason_availability(row["allocation_reason"])])

    source_values =
      source_availabilities(row["source_station_calendar_entry"]) ++
        source_availabilities(row["source_station_calendar_overlaps"])

    (direct_values ++ List.wrap(row["station_calendar_overlap_availabilities"]) ++ source_values)
    |> Enum.map(&status_token/1)
    |> Enum.filter(
      &(&1 in ["available", "unavailable", "maintenance", "reserved", "reduced_capacity"])
    )
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp reason_availability(reason) do
    case ValueEncoding.normalized_token(reason) do
      "ground_station_unavailable" -> "unavailable"
      "ground_station_reserved" -> "reserved"
      "station_reserved" -> "reserved"
      "station_maintenance" -> "maintenance"
      "ground_station_capacity_zero" -> "reduced_capacity"
      _reason -> nil
    end
  end

  defp source_availabilities(nil), do: []

  defp source_availabilities(entries) when is_list(entries),
    do: Enum.flat_map(entries, &source_availabilities/1)

  defp source_availabilities(%{} = entry),
    do: [entry["availability"], entry["status"], entry["station_availability"]]

  defp source_availabilities(_entry), do: []

  defp status_token(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> String.replace(~r/[\s-]+/, "_")
    |> case do
      value when value in ["outage", "down", "offline"] -> "unavailable"
      value -> value
    end
  end

  defp status_token(value) when is_atom(value), do: value |> Atom.to_string() |> status_token()
  defp status_token(value), do: value

  defp rank_string(row),
    do: Map.update(row, "station_calendar_precedence_rank", nil, &to_string/1)

  defp direction_pairs(rows), do: Enum.map(rows, &{summary_direction(&1), summary_contact_id(&1)})

  defp grouped_contact_ids(rows, row_field),
    do: rows |> Enum.map(&{group_key(&1, row_field), summary_contact_id(&1)}) |> grouped_ids()

  defp contact_id_count(rows) do
    case rows |> Enum.map(&summary_contact_id/1) |> sorted_values() do
      nil -> 0
      contact_ids -> length(contact_ids)
    end
  end

  # Report fields

  defp ground_station_contact_ids(report) do
    @ground_station_fields
    |> Enum.map(&Map.get(report, &1))
    |> Enum.filter(&is_map/1)
    |> Enum.reduce(%{}, fn map, acc ->
      Map.merge(acc, map_value_lists(map) || %{}, fn _key, left, right ->
        sorted_values(List.wrap(left) ++ List.wrap(right))
      end)
    end)
    |> non_empty_map()
  end

  defp fallback_contact_count(report) do
    {list_fields, flat_fields, nested_fields} = @contact_id_fields
    contact_id_lists = report |> values(list_fields) |> Enum.filter(&is_list/1)
    flat_maps = report |> values(flat_fields) |> Enum.filter(&is_map/1)
    nested_maps = report |> values(nested_fields) |> Enum.filter(&is_map/1)

    if contact_id_lists != [] or flat_maps != [] or nested_maps != [] do
      List.flatten(contact_id_lists)
      |> Kernel.++(Enum.flat_map(flat_maps, &ContactIntent.string_list_map_contact_ids/1))
      |> Kernel.++(
        Enum.flat_map(nested_maps, &ContactIntent.nested_string_list_map_contact_ids/1)
      )
      |> ContactIntent.count_unique_contact_ids()
    else
      numeric_report_count(report, "station_pressure_contact_count")
    end
  end

  defp fallback_review_contact_count(report) do
    if Map.has_key?(report, "station_pressure_review_contact_ids") do
      case Map.get(report, "station_pressure_review_contact_ids") do
        ids when is_list(ids) -> ContactIntent.count_unique_contact_ids(ids)
        _ids -> 0
      end
    else
      numeric_report_count(report, "station_pressure_review_contact_count")
    end
  end

  defp values(report, fields), do: Enum.map(fields, &Map.get(report, &1))
end
