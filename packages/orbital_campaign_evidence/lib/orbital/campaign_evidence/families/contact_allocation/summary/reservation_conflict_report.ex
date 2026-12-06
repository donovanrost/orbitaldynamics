defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary.ReservationConflictReport do
  @moduledoc false
  # Values read from one `contact_allocation_report.v2` about station reservation
  # conflicts: the rows whose station reservation did not match, grouped by match
  # status and direction. Explicit report fields are used when the report has no
  # such rows.

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Summary.Report
  alias Orbital.CampaignEvidence.Families.ContactIntent.Summary, as: ContactIntent
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [merge_nested_string_list_maps: 1, numeric_report_count: 2]

  import Report,
    only: [
      grouped_contact_ids: 4,
      grouped_counts: 1,
      grouped_ids: 1,
      group_key: 2,
      id_map_counts: 1,
      map_value_lists: 1,
      summary_contact_id: 1,
      summary_direction: 1
    ]

  @contact_id_lists ["reservation_conflict_contact_ids"]

  @contact_id_maps [
    "reservation_conflict_contact_ids_by_match_status",
    "reservation_conflict_contact_ids_by_direction"
  ]

  @nested_contact_id_maps [
    "reservation_conflict_contact_ids_by_direction_and_ground_station_id",
    "reservation_conflict_contact_ids_by_direction_and_ground_station"
  ]

  def contact_count(report) do
    case rows(report) do
      [] -> fallback_contact_count(report)
      rows -> length(rows)
    end
  end

  def contact_ids(report),
    do: report |> rows() |> Report.contact_ids(report, "reservation_conflict_contact_ids")

  def match_status_counts(report) do
    case rows(report) do
      [] -> Map.get(report, "reservation_conflict_match_status_counts")
      rows -> Counts.normalized_rows(rows, "station_reservation_match_status")
    end
  end

  def contact_ids_by_match_status(report) do
    report
    |> rows()
    |> grouped_contact_ids(
      report,
      "reservation_conflict_contact_ids_by_match_status",
      "station_reservation_match_status"
    )
  end

  def reservation_ids_by_match_status(report) do
    case rows(report) do
      [] ->
        report
        |> Map.get("reservation_conflict_reservation_ids_by_match_status")
        |> map_value_lists()

      rows ->
        rows
        |> Enum.map(fn row ->
          {group_key(row, "station_reservation_match_status"),
           Encoding.stable_id_or_nil(row["station_reservation_id"])}
        end)
        |> grouped_ids()
    end
  end

  def direction_counts(report) do
    case rows(report) do
      [] -> report |> Map.get("reservation_conflict_contact_ids_by_direction") |> id_map_counts()
      rows -> rows |> direction_pairs() |> grouped_counts()
    end
  end

  def contact_ids_by_direction(report) do
    case rows(report) do
      [] ->
        report |> Map.get("reservation_conflict_contact_ids_by_direction") |> map_value_lists()

      rows ->
        rows |> direction_pairs() |> grouped_ids()
    end
  end

  def contact_ids_by_direction_and_station(report) do
    case rows(report) do
      [] ->
        [
          "reservation_conflict_contact_ids_by_direction_and_ground_station",
          "reservation_conflict_contact_ids_by_direction_and_ground_station_id"
        ]
        |> Enum.map(&Map.get(report, &1))
        |> merge_nested_string_list_maps()

      rows ->
        Report.contact_ids_by_direction_and_station(rows)
    end
  end

  @doc """
  Distinct contact ids across the reservation conflict id lists and maps `summary`
  carries (present keys only), or its `reservation_conflict_contact_count`.
  """
  def fallback_contact_count(summary) do
    case contact_ids_from_fields(summary) do
      nil -> numeric_report_count(summary, "reservation_conflict_contact_count")
      contact_ids -> ContactIntent.count_unique_contact_ids(contact_ids)
    end
  end

  defp contact_ids_from_fields(summary) do
    contact_id_lists = present_values(summary, @contact_id_lists)
    flat_maps = present_values(summary, @contact_id_maps)
    nested_maps = present_values(summary, @nested_contact_id_maps)

    if contact_id_lists != [] or flat_maps != [] or nested_maps != [] do
      contact_id_lists
      |> Enum.flat_map(&if(is_list(&1), do: &1, else: []))
      |> Kernel.++(Enum.flat_map(flat_maps, &ContactIntent.string_list_map_contact_ids/1))
      |> Kernel.++(
        Enum.flat_map(nested_maps, &ContactIntent.nested_string_list_map_contact_ids/1)
      )
    end
  end

  defp present_values(summary, fields) do
    fields
    |> Enum.filter(&Map.has_key?(summary, &1))
    |> Enum.map(&Map.get(summary, &1))
  end

  defp rows(report) do
    report
    |> Map.get("rows", [])
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Report.normalize_row(Encoding.stringify_keys(&1)))
    |> Enum.filter(fn row ->
      ValueEncoding.normalized_token(row["station_reservation_match_status"]) not in [
        nil,
        "",
        "matched",
        "owner_matched"
      ]
    end)
  end

  defp direction_pairs(rows), do: Enum.map(rows, &{summary_direction(&1), summary_contact_id(&1)})
end
