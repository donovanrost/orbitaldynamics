defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary.ProviderReservationReport do
  @moduledoc false
  # Values read from one `contact_allocation_report.v2` about provider reservation
  # requests: allocated rows that carry a station reservation are request candidates;
  # a candidate whose reservation matched is ready to request, the others need review,
  # and rows that are not candidates need no request.
  #
  # A report built from a provider reservation request summary with its full rows
  # present derives every value from the rows. Otherwise explicit report fields are
  # used when no row qualifies. Contact id lists are compared as strings.

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2]

  import Report,
    only: [
      contact_ids_by_direction_and_station: 1,
      group_key: 2,
      grouped_ids: 1,
      map_value_lists: 1,
      nested_map_value_lists: 1,
      summary_contact_id: 1,
      summary_direction: 1
    ]

  # Counts

  def candidate_contact_count(report) do
    case candidate_rows(report) do
      [] -> numeric_report_count(report, "provider_reservation_candidate_contact_count")
      rows -> length(rows)
    end
  end

  def request_contact_count(report) do
    case report |> candidate_rows() |> Enum.filter(&request_row?/1) do
      [] -> numeric_report_count(report, "provider_reservation_request_contact_count")
      rows -> length(rows)
    end
  end

  def review_contact_count(report) do
    case report |> candidate_rows() |> Enum.reject(&request_ready_row?/1) do
      [] -> numeric_report_count(report, "provider_reservation_review_contact_count")
      rows -> length(rows)
    end
  end

  def no_request_contact_count(report) do
    rows = Report.rows(report)

    if request_summary_rows?(report) and rows != [] do
      rows |> no_request_rows() |> length()
    else
      case numeric_report_count(report, "provider_reservation_no_request_contact_count") do
        count when count > 0 ->
          count

        _count ->
          case candidate_rows(report) do
            [] -> 0
            candidate_rows -> length(rows) - length(candidate_rows)
          end
      end
    end
  end

  def request_status_counts(report) do
    case Map.get(report, "provider_reservation_request_status") do
      status when is_binary(status) and status != "" ->
        %{status => 1}

      _status ->
        cond do
          review_contact_count(report) > 0 -> %{"review_required" => 1}
          request_contact_count(report) > 0 -> %{"request_ready" => 1}
          true -> nil
        end
    end
  end

  # Request and review contacts

  def request_contact_ids(report),
    do: contact_ids(report, "provider_reservation_request_contact_ids", &request_row?/1)

  def review_contact_ids(report),
    do: contact_ids(report, "provider_reservation_review_contact_ids", &review_row?/1)

  def request_contact_ids_by_station(report) do
    contact_ids_by(
      report,
      [
        "provider_reservation_request_contact_ids_by_ground_station_id",
        "provider_reservation_request_contact_ids_by_ground_station"
      ],
      "ground_station_id",
      &request_row?/1
    )
  end

  def review_contact_ids_by_station(report) do
    contact_ids_by(
      report,
      [
        "provider_reservation_review_contact_ids_by_ground_station_id",
        "provider_reservation_review_contact_ids_by_ground_station"
      ],
      "ground_station_id",
      &review_row?/1
    )
  end

  def request_contact_ids_by_direction(report) do
    contact_ids_by(
      report,
      ["provider_reservation_request_contact_ids_by_direction"],
      "direction",
      &request_row?/1
    )
  end

  def review_contact_ids_by_direction(report) do
    contact_ids_by(
      report,
      ["provider_reservation_review_contact_ids_by_direction"],
      "direction",
      &review_row?/1
    )
  end

  def request_contact_ids_by_direction_and_station(report) do
    contact_ids_by_direction_and_station(
      report,
      [
        "provider_reservation_request_contact_ids_by_direction_and_ground_station_id",
        "provider_reservation_request_contact_ids_by_direction_and_ground_station"
      ],
      &request_row?/1
    )
  end

  def review_contact_ids_by_direction_and_station(report) do
    contact_ids_by_direction_and_station(
      report,
      [
        "provider_reservation_review_contact_ids_by_direction_and_ground_station_id",
        "provider_reservation_review_contact_ids_by_direction_and_ground_station"
      ],
      &review_row?/1
    )
  end

  def request_contact_ids_by_match_status(report) do
    by_match_status(
      report,
      "provider_reservation_request_contact_ids_by_match_status",
      &request_row?/1,
      &contact_id_pairs/1
    )
  end

  def review_contact_ids_by_match_status(report) do
    by_match_status(
      report,
      "provider_reservation_review_contact_ids_by_match_status",
      &review_row?/1,
      &contact_id_pairs/1
    )
  end

  def request_ids_by_match_status(report) do
    by_match_status(
      report,
      "provider_reservation_request_ids_by_match_status",
      &request_row?/1,
      &reservation_id_pairs/1
    )
  end

  def review_ids_by_match_status(report) do
    by_match_status(
      report,
      "provider_reservation_review_ids_by_match_status",
      &review_row?/1,
      &reservation_id_pairs/1
    )
  end

  # Contacts that need no request

  def no_request_contact_ids(report) do
    no_request_value(
      report,
      fn ->
        report
        |> Map.get("provider_reservation_no_request_contact_ids", [])
        |> List.wrap()
        |> sorted_strings()
      end,
      [],
      &(&1 |> Enum.map(fn row -> summary_contact_id(row) end) |> sorted_strings())
    )
  end

  def no_request_contact_ids_by_direction(report) do
    no_request_value(
      report,
      fn ->
        report
        |> Map.get("provider_reservation_no_request_contact_ids_by_direction")
        |> map_value_lists()
      end,
      nil,
      &(&1
        |> Enum.map(fn row -> {summary_direction(row), summary_contact_id(row)} end)
        |> grouped_ids())
    )
  end

  def no_request_contact_ids_by_direction_and_station(report) do
    no_request_value(
      report,
      fn ->
        Enum.find_value(
          [
            "provider_reservation_no_request_contact_ids_by_direction_and_ground_station_id",
            "provider_reservation_no_request_contact_ids_by_direction_and_ground_station"
          ],
          &(report |> Map.get(&1) |> nested_map_value_lists())
        )
      end,
      nil,
      &contact_ids_by_direction_and_station/1
    )
  end

  # Rows

  defp candidate_rows(report), do: report |> Report.rows() |> Enum.filter(&candidate_row?/1)

  defp candidate_row?(row) do
    row["allocation_status"] == "allocated" and
      effective_allocation_status(row) == "allocated" and
      station_reservation?(row)
  end

  defp request_row?(row), do: candidate_row?(row) and request_ready_row?(row)

  defp review_row?(row), do: candidate_row?(row) and not request_ready_row?(row)

  defp request_ready_row?(row) do
    ValueEncoding.normalized_token(row["station_reservation_match_status"]) in [
      "matched",
      "owner_matched"
    ] and station_reservation_ids(row) != []
  end

  defp no_request_rows(rows), do: Enum.reject(rows, &candidate_row?/1)

  # Reports built from a provider reservation request summary that kept its rows.
  defp request_summary_rows?(report) do
    Map.get(report, "source_summary_full_rows_present") == true and
      Map.get(report, "source_summary_schema_contract") ==
        "contact_allocation_provider_reservation_request_summary.v2"
  end

  defp station_reservation_ids(row) do
    [row["station_reservation_id"], row["station_calendar_reservation_ids"]]
    |> List.flatten()
    |> Enum.map(&Encoding.stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp effective_allocation_status(%{"effective_allocation_status" => status})
       when is_binary(status) and status != "",
       do: ValueEncoding.normalized_token(status)

  defp effective_allocation_status(%{"allocation_status" => "allocated"} = row) do
    if ValueEncoding.normalized_token(row["approval_status"]) == "blocked_by_policy",
      do: "policy_blocked",
      else: "allocated"
  end

  defp effective_allocation_status(row),
    do: ValueEncoding.normalized_token(row["allocation_status"])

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

  # Row selection: summary rows derive every value; otherwise rows matching `filter`
  # are used and explicit report fields fill in when none match.

  defp selected_rows(report, filter) do
    rows = Report.rows(report)
    filtered_rows = Enum.filter(rows, filter)
    {request_summary_rows?(report) and rows != [], filtered_rows}
  end

  defp contact_ids(report, fallback_field, filter) do
    case selected_rows(report, filter) do
      {false, []} -> report |> Map.get(fallback_field, []) |> List.wrap() |> sorted_strings()
      {_summary_rows?, rows} -> rows |> Enum.map(&summary_contact_id/1) |> sorted_strings()
    end
  end

  defp contact_ids_by(report, fallback_fields, row_field, filter) do
    case selected_rows(report, filter) do
      {false, []} ->
        Enum.find_value(fallback_fields, &(report |> Map.get(&1) |> map_value_lists()))

      {_summary_rows?, rows} ->
        rows |> Enum.map(&{group_key(&1, row_field), summary_contact_id(&1)}) |> grouped_ids()
    end
  end

  defp contact_ids_by_direction_and_station(report, fallback_fields, filter) do
    case selected_rows(report, filter) do
      {false, []} ->
        Enum.find_value(fallback_fields, &(report |> Map.get(&1) |> nested_map_value_lists()))

      {_summary_rows?, rows} ->
        contact_ids_by_direction_and_station(rows)
    end
  end

  defp by_match_status(report, fallback_field, filter, row_pairs) do
    case selected_rows(report, filter) do
      {false, []} -> report |> Map.get(fallback_field) |> map_value_lists()
      {_summary_rows?, rows} -> rows |> Enum.flat_map(row_pairs) |> grouped_ids()
    end
  end

  defp contact_id_pairs(row), do: [{match_status(row), summary_contact_id(row)}]

  defp reservation_id_pairs(row),
    do: row |> station_reservation_ids() |> Enum.map(&{match_status(row), &1})

  defp match_status(row), do: group_key(row, "station_reservation_match_status")

  # Summary rows: the rows that are not candidates. Otherwise the explicit report
  # value, and the non-candidate rows only when the report has candidates.
  defp no_request_value(report, explicit, no_candidates, from_rows) do
    rows = Report.rows(report)

    if request_summary_rows?(report) and rows != [] do
      rows |> no_request_rows() |> from_rows.()
    else
      case explicit.() do
        nil ->
          case candidate_rows(report) do
            [] -> no_candidates
            _candidate_rows -> rows |> no_request_rows() |> from_rows.()
          end

        explicit_value ->
          explicit_value
      end
    end
  end

  defp sorted_strings(values) do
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
end
