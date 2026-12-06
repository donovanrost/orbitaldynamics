defmodule Orbital.CampaignEvidence.Families.StationReservation.HoldSummary do
  @moduledoc false

  # A station reservation hold summary preserved as a station reservation
  # report: its review rows split into affected contacts and provider calendar
  # contention groups, with the holds (reservation ids) they carry counted and
  # grouped by status, reserver, expiration status and row type.
  #
  # Summaries are key-stringified, so their rows are too.

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [compact_map: 1, sorted_string_values: 1]

  alias Orbital.Artifact.Encoding

  alias Orbital.Lineage.Aggregate
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  @contact_id_fields ["contact_id", "source_contact_id", "candidate_id"]
  @reservation_id_fields [
    "station_reservation_id",
    "station_calendar_reservation_ids",
    "reservation_id",
    "reservation_ids"
  ]
  @reservation_status_fields [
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
  @expires_at_fields [
    "station_reservation_expires_at_s",
    "station_calendar_reservation_expires_at_s",
    "reservation_expires_at_s",
    "reservation_expires_at"
  ]
  @expiration_status_fields ["station_reservation_expiration_status"]

  def summary?(summary) do
    summary["model"] == "artifact_only_station_reservation_hold_summary" and
      is_list(summary["review_rows"])
  end

  def report(summary) do
    {affected_rows, provider_rows} = split_rows(summary, "review_rows")

    %{
      "schema_contract" => "station_reservation_report.v2",
      "model" => "preserved_station_reservation_hold_summary",
      "source" => summary["source"],
      "source_summary_model" => summary["model"],
      "source_summary_schema_contract" => summary["schema_contract"],
      "source_artifact_type" => summary["source_artifact_type"],
      "trust_boundary" => Map.get(summary, "trust_boundary"),
      "assumptions" => summary["assumptions"]
    }
    |> Map.merge(%{
      "affected_contacts" => affected_rows,
      "provider_calendar_contention_groups" => provider_rows
    })
    |> Map.merge(hold_fields(affected_rows, provider_rows))
    |> put_provenance(summary["provenance"])
    |> compact_map()
  end

  @doc "A summary's `rows_field` map rows: affected contacts, then provider contention groups."
  def split_rows(summary, rows_field) do
    summary
    |> Map.get(rows_field, [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.split_with(
      &(&1["reservation_review_row_type"] != "provider_calendar_contention_group")
    )
  end

  defp hold_fields(affected_rows, provider_rows) do
    all_rows = affected_rows ++ provider_rows

    reservation_hold_ids =
      all_rows |> Enum.flat_map(&row_values(&1, @reservation_id_fields)) |> stable_ids()

    %{
      "reservation_hold_count" => length(reservation_hold_ids),
      "affected_contact_reservation_hold_count" => hold_row_count(affected_rows),
      "provider_calendar_contention_hold_count" => hold_row_count(provider_rows),
      "reservation_hold_review_status" => hold_review_status(affected_rows, provider_rows),
      "reservation_hold_expiration_count" =>
        Enum.count(all_rows, &(row_values(&1, @expires_at_fields) != [])),
      "earliest_reservation_hold_expires_at_s" => earliest_expires_at_s(all_rows),
      "reservation_hold_expiration_status_counts" =>
        all_rows
        |> Enum.map(&Map.get(&1, "station_reservation_expiration_status"))
        |> Aggregate.token_frequencies(),
      "reservation_hold_status_counts" =>
        all_rows
        |> Enum.flat_map(&row_values(&1, @reservation_status_fields))
        |> Enum.map(&ValueEncoding.encode_value_preserving_lists/1)
        |> Aggregate.frequencies(),
      "reservation_hold_ids" => reservation_hold_ids,
      "reservation_hold_ids_by_expiration_status" =>
        reservation_ids_by(all_rows, @expiration_status_fields),
      "reservation_hold_ids_by_status" =>
        reservation_ids_by(all_rows, @reservation_status_fields),
      "reservation_hold_ids_by_reserved_by" => reservation_ids_by(all_rows, @reserved_by_fields),
      "reservation_hold_ids_by_row_type" =>
        reservation_ids_by(all_rows, ["reservation_review_row_type"]),
      "reservation_hold_contact_ids_by_expiration_status" =>
        group_ids(affected_rows, &contact_ids/1, @expiration_status_fields),
      "review_contact_ids" =>
        affected_rows
        |> Enum.flat_map(&row_values(&1, @contact_id_fields))
        |> sorted_string_values()
    }
  end

  defp hold_review_status([], []), do: nil
  defp hold_review_status(_affected_rows, _provider_rows), do: "review_required"

  defp hold_row_count(rows), do: Enum.count(rows, &(reservation_ids(&1) != []))

  defp earliest_expires_at_s(rows) do
    rows
    |> Enum.flat_map(&row_values(&1, @expires_at_fields))
    |> List.flatten()
    |> Enum.map(&Encoding.numeric_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.min(fn -> nil end)
  end

  defp reservation_ids_by(rows, grouping_fields),
    do: group_ids(rows, &reservation_ids/1, grouping_fields)

  # Each row's ids under each of its stable grouping values.
  defp group_ids(rows, ids_fun, grouping_fields) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      ids = ids_fun.(row)

      groups =
        row
        |> row_values(grouping_fields)
        |> Enum.map(&Encoding.stable_id_or_nil/1)
        |> Enum.reject(&is_nil/1)
        |> Enum.uniq()

      put_group_ids(acc, groups, ids)
    end)
    |> case do
      map when map_size(map) == 0 -> nil
      map -> map
    end
  end

  defp put_group_ids(acc, _groups, []), do: acc
  defp put_group_ids(acc, [], _ids), do: acc

  defp put_group_ids(acc, groups, ids) do
    Enum.reduce(groups, acc, fn group, acc ->
      Map.update(acc, group, ids, fn current -> (current ++ ids) |> Enum.uniq() |> Enum.sort() end)
    end)
  end

  defp reservation_ids(row), do: row |> row_values(@reservation_id_fields) |> stable_ids()
  defp contact_ids(row), do: row |> row_values(@contact_id_fields) |> sorted_string_values()

  defp stable_ids(values) do
    values
    |> Enum.map(&Encoding.stable_id_or_nil/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp row_values(row, fields) do
    fields
    |> Enum.flat_map(&List.wrap(Map.get(row, &1)))
    |> Enum.map(&ValueEncoding.encode_value_preserving_lists/1)
    |> Enum.reject(&(&1 in [nil, ""]))
  end

  defp put_provenance(report, nil), do: report
  defp put_provenance(report, provenance), do: Map.put(report, "provenance", provenance)
end
