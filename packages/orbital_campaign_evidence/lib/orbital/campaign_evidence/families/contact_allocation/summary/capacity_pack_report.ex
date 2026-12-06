defmodule Orbital.CampaignEvidence.Families.ContactAllocation.Summary.CapacityPackReport do
  @moduledoc false
  # Values read from one `contact_allocation_report.v2` about reduced station capacity
  # packing: the rows a capacity pack selected or deferred, the capacity fraction they
  # required, and the reduced capacity pack groups. Explicit report fields are used
  # when the report has no rows (or groups) to derive a value from.
  #
  # Unlike the other contact allocation readers, contact id lists here are compared
  # as strings (`sorted_strings/1`), and fallback id maps drop blank keys.

  alias Orbital.Artifact.Encoding

  alias Orbital.CampaignEvidence.Families.ContactAllocation.Summary.Report
  alias Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Counts
  alias Orbital.CampaignEvidence.CandidateRefresh.ValueEncoding

  import Orbital.CampaignEvidence.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2]

  import Report, only: [group_key: 2, grouped_ids: 1, non_empty_map: 1, summary_contact_id: 1]

  # Fallback for the contact count: the contact id maps a report may carry.
  @contact_id_map_fields [
    "capacity_pack_contact_ids_by_ground_station_id",
    "capacity_pack_contact_ids_by_ground_station",
    "capacity_pack_contact_ids_by_direction",
    "capacity_pack_contact_ids_by_status",
    "capacity_pack_selected_contact_ids_by_ground_station_id",
    "capacity_pack_selected_contact_ids_by_ground_station",
    "capacity_pack_selected_contact_ids_by_direction",
    "capacity_pack_deferred_contact_ids_by_ground_station_id",
    "capacity_pack_deferred_contact_ids_by_ground_station",
    "capacity_pack_deferred_contact_ids_by_direction",
    "required_capacity_fraction_contact_ids_by_source"
  ]

  # Pack status and groups

  def status_counts(report) do
    case rows(report) do
      [] -> Report.explicit_count_map(report, "capacity_pack_status_counts")
      rows -> Counts.normalized_rows(rows, "capacity_pack_status")
    end
  end

  def contact_status_counts(report) do
    report
    |> rows()
    |> Enum.flat_map(fn row ->
      contact_id = summary_contact_id(row)
      status = normalized_token(row["capacity_pack_status"])

      if contact_id in [nil, ""] or status in [nil, ""], do: [], else: [{status, contact_id}]
    end)
    |> Report.grouped_counts()
    |> case do
      nil -> report |> Map.get("capacity_pack_contact_ids_by_status") |> id_map_counts()
      counts -> counts
    end
  end

  def contact_ids_by_status(report),
    do:
      report
      |> rows()
      |> contact_ids_by(report, "capacity_pack_contact_ids_by_status", "capacity_pack_status")

  def contact_count(report) do
    case capacity_pack_rows(report) do
      [] -> fallback_contact_count(report)
      rows -> rows |> Enum.map(&summary_contact_id/1) |> Enum.uniq() |> length()
    end
  end

  def reduced_group_count(report) do
    case reduced_groups(report) do
      [] -> numeric_report_count(report, "reduced_capacity_pack_group_count")
      groups -> length(groups)
    end
  end

  def reduced_status_counts(report) do
    case reduced_groups(report) do
      [] -> Map.get(report, "reduced_capacity_pack_status_counts")
      groups -> Counts.normalized_rows(groups, "pack_status")
    end
  end

  def group_ids(report) do
    case reduced_groups(report) do
      [] -> report |> Map.get("capacity_pack_group_ids", []) |> List.wrap() |> sorted_strings()
      groups -> groups |> Enum.map(&pack_group_id/1) |> sorted_strings()
    end
  end

  def group_ids_by_status(report) do
    case reduced_groups(report) do
      [] ->
        report |> Map.get("capacity_pack_group_ids_by_status") |> map_value_lists()

      groups ->
        groups
        |> Enum.map(&{normalized_token(&1["pack_status"]), pack_group_id(&1)})
        |> grouped_ids()
    end
  end

  def packed_contact_ids(report),
    do: reduced_contact_ids(report, "reduced_capacity_packed_contact_ids", &packed_row?/1)

  def deferred_contact_ids(report),
    do: reduced_contact_ids(report, "reduced_capacity_deferred_contact_ids", &deferred_row?/1)

  # Required capacity

  def required_capacity_source_counts(report) do
    case capacity_pack_rows(report) do
      [] -> Report.explicit_count_map(report, "required_capacity_fraction_source_counts")
      rows -> Counts.normalized_rows(rows, "required_capacity_fraction_source")
    end
  end

  def required_capacity_contact_ids_by_source(report) do
    report
    |> rows()
    |> contact_ids_by(
      report,
      "required_capacity_fraction_contact_ids_by_source",
      "required_capacity_fraction_source"
    )
  end

  def required_fraction(report),
    do: fraction(report, "capacity_pack_required_capacity_fraction", &any_row?/1)

  def selected_required_fraction(report),
    do: fraction(report, "capacity_pack_selected_required_capacity_fraction", &selected_row?/1)

  def deferred_required_fraction(report),
    do: fraction(report, "capacity_pack_deferred_required_capacity_fraction", &deferred_row?/1)

  def required_fraction_by_status(report) do
    fraction_by(
      report,
      "capacity_pack_required_capacity_fraction_by_status",
      "capacity_pack_status",
      &any_row?/1
    )
  end

  def required_fraction_by_station(report) do
    fraction_by(
      report,
      "capacity_pack_required_capacity_fraction_by_ground_station_id",
      "ground_station_id",
      &any_row?/1
    )
  end

  def selected_required_fraction_by_station(report) do
    fraction_by(
      report,
      "capacity_pack_selected_required_capacity_fraction_by_ground_station_id",
      "ground_station_id",
      &selected_row?/1
    )
  end

  def deferred_required_fraction_by_station(report) do
    fraction_by(
      report,
      "capacity_pack_deferred_required_capacity_fraction_by_ground_station_id",
      "ground_station_id",
      &deferred_row?/1
    )
  end

  def required_fraction_by_direction(report) do
    fraction_by(
      report,
      "capacity_pack_required_capacity_fraction_by_direction",
      "direction",
      &any_row?/1
    )
  end

  def selected_required_fraction_by_direction(report) do
    fraction_by(
      report,
      "capacity_pack_selected_required_capacity_fraction_by_direction",
      "direction",
      &selected_row?/1
    )
  end

  def deferred_required_fraction_by_direction(report) do
    fraction_by(
      report,
      "capacity_pack_deferred_required_capacity_fraction_by_direction",
      "direction",
      &deferred_row?/1
    )
  end

  # Packed contacts by station and direction

  def contact_ids_by_station(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_contact_ids_by_ground_station_id",
      "ground_station_id",
      &any_row?/1
    )
  end

  def selected_contact_ids_by_station(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_selected_contact_ids_by_ground_station_id",
      "ground_station_id",
      &selected_row?/1
    )
  end

  def deferred_contact_ids_by_station(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_deferred_contact_ids_by_ground_station_id",
      "ground_station_id",
      &deferred_row?/1
    )
  end

  def contact_ids_by_direction(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_contact_ids_by_direction",
      "direction",
      &any_row?/1
    )
  end

  def selected_contact_ids_by_direction(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_selected_contact_ids_by_direction",
      "direction",
      &selected_row?/1
    )
  end

  def deferred_contact_ids_by_direction(report) do
    packed_contact_ids_by(
      report,
      "capacity_pack_deferred_contact_ids_by_direction",
      "direction",
      &deferred_row?/1
    )
  end

  # Rows and groups

  defp rows(report),
    do: report |> Map.get("rows", []) |> Enum.map(&Encoding.stringify_keys/1)

  # Rows a capacity pack placed: with a pack status and a numeric required fraction.
  defp capacity_pack_rows(report) do
    report
    |> rows()
    |> Enum.filter(fn row ->
      normalized_token(row["capacity_pack_status"]) not in [nil, ""] and
        is_number(numeric_value(row["required_capacity_fraction"]))
    end)
  end

  defp reduced_groups(report) do
    report
    |> Map.get("reduced_capacity_pack_groups", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Encoding.stringify_keys/1)
  end

  defp pack_group_id(group) do
    stable_id_or_nil(group["contention_group_id"]) ||
      stable_id_or_nil(group["capacity_pack_group_id"]) ||
      stable_id_or_nil(group["pack_group_id"])
  end

  defp any_row?(_row), do: true

  defp packed_row?(row),
    do: pack_status(row) == "selected_by_reduced_station_capacity_pack"

  defp deferred_row?(row),
    do: pack_status(row) == "deferred_by_reduced_station_capacity_pack"

  defp selected_row?(row) do
    pack_status(row) in [
      "selected_by_contention_resolution",
      "selected_by_reduced_station_capacity_pack"
    ]
  end

  defp pack_status(row), do: normalized_token(row["capacity_pack_status"])

  defp reduced_contact_ids(report, fallback_field, filter) do
    case rows(report) do
      [] -> report |> Map.get(fallback_field, []) |> List.wrap() |> sorted_strings()
      rows -> rows |> Enum.filter(filter) |> Enum.map(&summary_contact_id/1) |> sorted_strings()
    end
  end

  defp contact_ids_by([], report, fallback_field, _row_field),
    do: report |> Map.get(fallback_field) |> map_value_lists()

  defp contact_ids_by(rows, _report, _fallback_field, row_field),
    do: rows |> Enum.map(&{group_key(&1, row_field), summary_contact_id(&1)}) |> grouped_ids()

  defp packed_contact_ids_by(report, fallback_field, row_field, filter) do
    report
    |> capacity_pack_rows()
    |> Enum.filter(filter)
    |> contact_ids_by(report, fallback_field, row_field)
  end

  defp fraction(report, fallback_field, filter) do
    case report |> capacity_pack_rows() |> Enum.filter(filter) do
      [] -> report |> Map.get(fallback_field) |> numeric_value()
      rows -> rows |> Enum.map(&numeric_value(&1["required_capacity_fraction"])) |> Enum.sum()
    end
  end

  defp fraction_by(report, fallback_field, row_field, filter) do
    case report |> capacity_pack_rows() |> Enum.filter(filter) do
      [] ->
        report |> Map.get(fallback_field) |> numeric_map()

      rows ->
        rows
        |> Enum.reduce(%{}, fn row, totals ->
          key = group_key(row, row_field)
          required_fraction = numeric_value(row["required_capacity_fraction"])

          if key in [nil, ""] or is_nil(required_fraction) do
            totals
          else
            Map.update(totals, key, required_fraction, &(&1 + required_fraction))
          end
        end)
        |> non_empty_map()
    end
  end

  defp fallback_contact_count(report) do
    case @contact_id_map_fields |> Enum.map(&Map.get(report, &1)) |> Enum.filter(&is_map/1) do
      [] ->
        numeric_report_count(report, "capacity_pack_contact_count")

      maps ->
        maps
        |> Enum.flat_map(&(&1 |> Map.values() |> Enum.flat_map(fn ids -> List.wrap(ids) end)))
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.map(&to_string/1)
        |> Enum.uniq()
        |> length()
    end
  end

  defp numeric_map(%{} = numeric_map) do
    numeric_map
    |> Enum.reduce(%{}, fn {key, value}, totals ->
      case numeric_value(value) do
        value when is_number(value) -> Map.put(totals, to_string(key), value)
        _value -> totals
      end
    end)
    |> non_empty_map()
  end

  defp numeric_map(_value), do: nil

  defp id_map_counts(%{} = ids_by_key) do
    ids_by_key
    |> Enum.map(fn {key, ids} -> {to_string(key), ids |> List.wrap() |> sorted_strings()} end)
    |> Enum.reject(fn {key, ids} -> key in [nil, ""] or ids in [nil, []] end)
    |> Map.new(fn {key, ids} -> {key, length(ids)} end)
    |> non_empty_map()
  end

  defp id_map_counts(_ids_by_key), do: nil

  defp map_value_lists(%{} = value_map) do
    value_map
    |> Enum.map(fn {key, values} ->
      {to_string(key), values |> List.wrap() |> sorted_strings()}
    end)
    |> Enum.reject(fn {key, values} -> key in [nil, ""] or values in [nil, []] end)
    |> Map.new()
    |> non_empty_map()
  end

  defp map_value_lists(_value), do: nil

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

  defp numeric_value(value), do: Encoding.numeric_or_nil(value)
  defp normalized_token(value), do: ValueEncoding.normalized_token(value)
  defp stable_id_or_nil(value), do: Encoding.stable_id_or_nil(value)
end
