defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary.StationReservationReport do
  @moduledoc false
  # Values read from one `contact_allocation_report.v2` about the station reservations
  # its rows carry: match status, reservation status and owner, reservation ids, and
  # when each reservation expires relative to the report's expiration time. Explicit
  # report fields are used when the report has no reservation rows.

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2]

  import Report,
    only: [
      group_key: 2,
      grouped_contact_ids: 4,
      grouped_ids: 1,
      map_value_lists: 1,
      sorted_values: 1,
      summary_contact_id: 1
    ]

  # Row expiration time: the first numeric value of these row fields, then of the same
  # fields on the row's source station calendar entry.
  @expiration_fields [
    "station_reservation_expires_at_s",
    "reservation_expires_at_s",
    "reservation_hold_expires_at_s",
    "hold_expires_at_s",
    "expires_at_s",
    "expires_at"
  ]

  # Reservations

  def match_status_counts(report),
    do:
      row_counts(
        report,
        "station_reservation_match_status_counts",
        "station_reservation_match_status"
      )

  def status_counts(report),
    do: row_counts(report, "station_reservation_status_counts", "station_reservation_status")

  def reserved_by_counts(report),
    do: row_counts(report, "station_reserved_by_counts", "station_reserved_by")

  def ids(report) do
    case rows(report) do
      [] ->
        report |> Map.get("station_reservation_ids", []) |> List.wrap() |> sorted_values()

      rows ->
        rows
        |> Enum.map(&ValueEncoding.stable_id_or_nil(&1["station_reservation_id"]))
        |> sorted_values()
    end
  end

  def contact_ids_by_match_status(report) do
    report
    |> rows()
    |> grouped_contact_ids(
      report,
      "station_reservation_contact_ids_by_match_status",
      "station_reservation_match_status"
    )
  end

  def contact_ids_by_status(report) do
    report
    |> rows()
    |> grouped_contact_ids(
      report,
      "station_reservation_contact_ids_by_status",
      "station_reservation_status"
    )
  end

  def contact_ids_by_reserved_by(report) do
    report
    |> rows()
    |> grouped_contact_ids(
      report,
      "station_reservation_contact_ids_by_reserved_by",
      "station_reserved_by"
    )
  end

  def ids_by_match_status(report),
    do:
      ids_by(
        report,
        "station_reservation_ids_by_match_status",
        "station_reservation_match_status"
      )

  def ids_by_status(report),
    do: ids_by(report, "station_reservation_ids_by_status", "station_reservation_status")

  def ids_by_reserved_by(report),
    do: ids_by(report, "station_reservation_ids_by_reserved_by", "station_reserved_by")

  # Expiration

  def expires_at_s(report) do
    case rows(report) do
      [] -> report |> Map.get("station_reservation_expires_at_s") |> number_list()
      rows -> rows |> Enum.map(&row_expires_at_s/1) |> number_list()
    end
  end

  def expiration_now_s(report),
    do: ValueEncoding.numeric_value(Map.get(report, "station_reservation_expiration_now_s"))

  def expiration_status_counts(report) do
    case expiration_rows(report) do
      [] -> Map.get(report, "station_reservation_expiration_status_counts")
      rows -> Counts.normalized_rows(rows, "station_reservation_expiration_status")
    end
  end

  def active_contact_count(report),
    do: expiration_count(report, "station_reservation_active_contact_count", "active")

  def expired_contact_count(report),
    do: expiration_count(report, "station_reservation_expired_contact_count", "expired")

  def declared_expiration_contact_count(report) do
    expiration_count(report, "station_reservation_declared_expiration_contact_count", "declared")
  end

  def missing_expiration_contact_count(report) do
    expiration_count(report, "station_reservation_missing_expiration_contact_count", "missing")
  end

  def earliest_expires_at_s(report) do
    case expiration_rows(report) do
      [] ->
        ValueEncoding.numeric_value(Map.get(report, "earliest_station_reservation_expires_at_s")) ||
          report
          |> Map.get("station_reservation_expires_at_s")
          |> number_list()
          |> List.wrap()
          |> Enum.min(fn -> nil end)

      rows ->
        rows
        |> Enum.map(& &1["station_reservation_summary_expires_at_s"])
        |> Enum.reject(&is_nil/1)
        |> Enum.min(fn -> nil end)
    end
  end

  def contact_ids_by_expiration_status(report) do
    case expiration_rows(report) do
      [] ->
        report
        |> Map.get("station_reservation_contact_ids_by_expiration_status")
        |> map_value_lists()

      rows ->
        rows
        |> Enum.map(&{&1["station_reservation_expiration_status"], summary_contact_id(&1)})
        |> grouped_ids()
    end
  end

  def ids_by_expiration_status(report) do
    case expiration_rows(report) do
      [] ->
        report |> Map.get("station_reservation_ids_by_expiration_status") |> map_value_lists()

      rows ->
        rows
        |> Enum.map(fn row ->
          {row["station_reservation_expiration_status"],
           ValueEncoding.stable_id_or_nil(row["station_reservation_id"])}
        end)
        |> grouped_ids()
    end
  end

  # Rows

  defp rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Report.normalize_row(ValueEncoding.stringify_keys(&1)))
    |> Enum.filter(&station_reservation?/1)
  end

  defp station_reservation?(row) do
    Enum.any?(
      [
        row["station_reservation_match_status"],
        row["station_reservation_status"],
        row["station_reserved_by"],
        row["station_reservation_id"],
        row["station_reservation_expires_at_s"],
        row["station_calendar_reservation_expires_at_s"],
        row["reservation_expires_at_s"]
      ],
      &(group_key(%{"value" => &1}, "value") not in [nil, ""])
    )
  end

  defp expiration_rows(report) do
    now_s = expiration_now_s(report)

    report
    |> rows()
    |> Enum.map(fn row ->
      expires_at_s = row_expires_at_s(row)

      row
      |> Map.put("station_reservation_summary_expires_at_s", expires_at_s)
      |> Map.put("station_reservation_expiration_status", expiration_status(expires_at_s, now_s))
    end)
  end

  defp row_expires_at_s(row) do
    entry_fields = Enum.map(@expiration_fields, &["source_station_calendar_entry", &1])

    (Enum.map(@expiration_fields, &Map.get(row, &1)) ++ Enum.map(entry_fields, &get_in(row, &1)))
    |> Enum.find_value(&ValueEncoding.numeric_value/1)
  end

  defp expiration_status(nil, _now_s), do: "missing"
  defp expiration_status(_expires_at_s, nil), do: "declared"
  defp expiration_status(expires_at_s, now_s) when expires_at_s <= now_s, do: "expired"
  defp expiration_status(_expires_at_s, _now_s), do: "active"

  defp row_counts(report, fallback_field, row_field) do
    case rows(report) do
      [] -> Map.get(report, fallback_field)
      rows -> Counts.normalized_rows(rows, row_field)
    end
  end

  defp ids_by(report, fallback_field, row_field) do
    case rows(report) do
      [] ->
        report |> Map.get(fallback_field) |> map_value_lists()

      rows ->
        rows
        |> Enum.map(fn row ->
          {group_key(row, row_field),
           ValueEncoding.stable_id_or_nil(row["station_reservation_id"])}
        end)
        |> grouped_ids()
    end
  end

  defp expiration_count(report, fallback_field, status) do
    case expiration_rows(report) do
      [] -> numeric_report_count(report, fallback_field)
      rows -> Enum.count(rows, &(&1["station_reservation_expiration_status"] == status))
    end
  end

  # Numbers de-duplicated and sorted (a single value counts as a list), nil when none.
  defp number_list(nil), do: nil

  defp number_list(values) when is_list(values) do
    values
    |> Enum.map(&ValueEncoding.numeric_value/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
    |> case do
      [] -> nil
      values -> values
    end
  end

  defp number_list(value), do: number_list([value])
end
