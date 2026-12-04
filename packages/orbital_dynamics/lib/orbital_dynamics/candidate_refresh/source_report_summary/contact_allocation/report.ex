defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.ContactAllocation.Report do
  @moduledoc false
  # Values read from one `contact_allocation_report.v1`: the allocation rows and the
  # statuses, outcomes, directions and resource blocking they carry. Explicit report
  # fields are used when the report has no rows to derive a value from.
  #
  # Also the row helpers the other contact allocation report readers share
  # (row normalization, contact ids, directions and contact id groupings).

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Counts
  alias OrbitalDynamics.CandidateRefresh.ValueEncoding

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [numeric_report_count: 2, sorted_string_values: 1]

  @allocated [{"allocation_status", "allocated"}]
  @returned_allocated [{"effective_allocation_status", "allocated"}]
  @deferred [{"allocation_status", "deferred"}]
  @blocked [{"allocation_status", "blocked"}]
  @policy_blocked [
    {"effective_allocation_status", "policy_blocked"},
    {"effective_allocation_status", "blocked_by_policy"}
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

  # Row counts and count maps

  def row_count(report), do: length(Map.get(report, "rows", []))

  def blocked_row_count(report) do
    report
    |> rows()
    |> Enum.count(&(effective_status(&1) in ["blocked", "policy_blocked", "blocked_by_policy"]))
  end

  def deferred_row_count(report),
    do: report |> rows() |> Enum.count(&(effective_status(&1) == "deferred"))

  def status_counts(report) do
    case rows(report) do
      [] -> explicit_count_map(report, "allocation_status_counts")
      rows -> Counts.normalized_rows(rows, "allocation_status")
    end
  end

  def effective_status_counts(report) do
    case rows(report) do
      [] ->
        explicit_count_map(report, "effective_allocation_status_counts")

      rows ->
        rows
        |> Enum.reduce(%{}, fn row, counts ->
          case effective_status(row) do
            status when status in [nil, ""] -> counts
            status -> Map.update(counts, status, 1, &(&1 + 1))
          end
        end)
        |> non_empty_map()
    end
  end

  def reason_counts(report),
    do: report |> Map.get("rows", []) |> Counts.normalized_rows("allocation_reason")

  def direction_counts(report) do
    case rows(report) do
      [] ->
        report |> Map.get("contact_ids_by_direction") |> id_map_counts()

      rows ->
        rows |> Enum.map(&{summary_direction(&1), summary_contact_id(&1)}) |> grouped_counts()
    end
  end

  def contact_ids_by_direction(report) do
    case rows(report) do
      [] -> report |> Map.get("contact_ids_by_direction") |> map_value_lists()
      rows -> rows |> Enum.map(&{summary_direction(&1), summary_contact_id(&1)}) |> grouped_ids()
    end
  end

  # Allocation outcomes

  def allocated_contact_ids(report),
    do: status_contact_ids(report, "allocated_contact_ids", @allocated)

  def allocated_contact_count(report),
    do: status_count(report, "allocated_contact_count", &(&1["allocation_status"] == "allocated"))

  def allocated_contact_ids_by_station(report) do
    status_contact_ids_by_station(
      report,
      ["allocated_contact_ids_by_ground_station_id", "allocated_contact_ids_by_ground_station"],
      @allocated
    )
  end

  def returned_allocated_contact_ids(report),
    do: status_contact_ids(report, "returned_allocated_contact_ids", @returned_allocated)

  def returned_allocated_contact_count(report) do
    status_count(
      report,
      "returned_allocated_contact_count",
      &(effective_status(&1) == "allocated")
    )
  end

  def returned_allocated_contact_ids_by_station(report) do
    status_contact_ids_by_station(
      report,
      [
        "returned_allocated_contact_ids_by_ground_station_id",
        "returned_allocated_contact_ids_by_ground_station"
      ],
      @returned_allocated
    )
  end

  def deferred_contact_ids(report),
    do: status_contact_ids(report, "deferred_contact_ids", @deferred)

  def deferred_contact_count(report),
    do: status_count(report, "deferred_contact_count", &(&1["allocation_status"] == "deferred"))

  def deferred_contact_ids_by_station(report) do
    status_contact_ids_by_station(
      report,
      ["deferred_contact_ids_by_ground_station_id", "deferred_contact_ids_by_ground_station"],
      @deferred
    )
  end

  def blocked_contact_ids(report), do: status_contact_ids(report, "blocked_contact_ids", @blocked)

  def blocked_contact_count(report),
    do: status_count(report, "blocked_contact_count", &(&1["allocation_status"] == "blocked"))

  def blocked_contact_ids_by_station(report) do
    status_contact_ids_by_station(
      report,
      ["blocked_contact_ids_by_ground_station_id", "blocked_contact_ids_by_ground_station"],
      @blocked
    )
  end

  def policy_blocked_contact_ids(report),
    do: status_contact_ids(report, "policy_blocked_contact_ids", @policy_blocked)

  def policy_blocked_allocated_contact_count(report) do
    status_count(
      report,
      "policy_blocked_allocated_contact_count",
      &(effective_status(&1) in ["policy_blocked", "blocked_by_policy"])
    )
  end

  def policy_blocked_contact_ids_by_station(report) do
    status_contact_ids_by_station(
      report,
      [
        "policy_blocked_contact_ids_by_ground_station_id",
        "policy_blocked_contact_ids_by_ground_station"
      ],
      @policy_blocked
    )
  end

  # Blocked inputs, resource blocking and review

  def status_blocked_contact_ids(report),
    do: report |> status_blocked_rows() |> contact_ids(report, "status_blocked_contact_ids")

  def status_blocked_contact_count(report),
    do: status_count(report, "status_blocked_contact_count", &status_blocked_row?/1)

  def resource_blocked_contact_ids(report),
    do: report |> resource_blocked_rows() |> contact_ids(report, "resource_blocked_contact_ids")

  def resource_blocked_contact_count(report),
    do: status_count(report, "resource_blocked_contact_count", &resource_blocked_row?/1)

  def resource_blocking_dimension_counts(report) do
    case resource_blocked_rows(report) do
      [] -> Map.get(report, "resource_blocking_dimension_counts")
      rows -> Counts.normalized_rows(rows, "resource_blocking_dimension")
    end
  end

  def resource_blocked_contact_ids_by_dimension(report) do
    report
    |> resource_blocked_rows()
    |> grouped_contact_ids(
      report,
      "resource_blocked_contact_ids_by_blocking_dimension",
      "resource_blocking_dimension"
    )
  end

  def resource_blocked_contact_ids_by_spacecraft(report) do
    report
    |> resource_blocked_rows()
    |> grouped_contact_ids(
      report,
      "resource_blocked_contact_ids_by_spacecraft_id",
      "spacecraft_id"
    )
  end

  def review_contact_ids(report) do
    report
    |> rows()
    |> Enum.filter(&review_row?/1)
    |> contact_ids(report, "review_contact_ids")
  end

  def contact_ids_by_allocation_reason(report) do
    report
    |> rows()
    |> grouped_contact_ids(report, "contact_ids_by_allocation_reason", "allocation_reason")
  end

  def invalid_contact_input_ids(report) do
    report
    |> rows()
    |> Enum.filter(&invalid_contact_input_row?/1)
    |> contact_ids(report, "invalid_contact_input_ids")
  end

  def invalid_contact_input_count(report),
    do: status_count(report, "invalid_contact_input_count", &invalid_contact_input_row?/1)

  def duplicate_contact_id_count(report) do
    case rows(report) do
      [] ->
        numeric_report_count(report, "duplicate_contact_id_count")

      rows ->
        rows
        |> Enum.filter(&duplicate_contact_row?/1)
        |> Enum.map(&summary_contact_id/1)
        |> Enum.reject(&(&1 in [nil, ""]))
        |> Enum.uniq()
        |> length()
    end
  end

  # Rows

  @doc "The report rows with string keys and normalized status fields."
  def rows(report),
    do:
      report |> Map.get("rows", []) |> Enum.map(&normalize_row(ValueEncoding.stringify_keys(&1)))

  def resource_blocked_rows(report), do: report |> rows() |> Enum.filter(&resource_blocked_row?/1)

  def effective_status(row) do
    Map.get(row, "effective_allocation_status") ||
      Map.get(row, "allocation_status") ||
      Map.get(row, "approval_status") ||
      get_in(row, ["policy_decision", "classification"])
  end

  def review_row?(row) do
    row["review_status"] == "operator_review_required" or
      row["allocation_status"] in ["blocked", "deferred"] or
      row["effective_allocation_status"] == "policy_blocked"
  end

  def normalize_row(row) do
    row
    |> normalize_status_field("allocation_status")
    |> normalize_status_field("effective_allocation_status")
    |> normalize_status_field("review_status")
    |> normalize_status_field("approval_status")
    |> normalize_policy_decision()
  end

  def summary_contact_id(row) do
    stable_id_or_nil(row["contact_id"]) ||
      stable_id_or_nil(row["id"]) ||
      stable_id_or_nil(get_in(row, ["activity_context", "activity_id"]))
  end

  def summary_direction(row) do
    [
      row["direction"],
      get_in(row, ["activity_context", "direction"]),
      get_in(row, ["source_contact_candidate", "direction"]),
      get_in(row, ["source_contact_candidate", "activity_context", "direction"]),
      get_in(row, ["source_contention_recommendation", "direction"]),
      row["type"],
      get_in(row, ["source_contact_candidate", "type"])
    ]
    |> Enum.map(&normalize_direction/1)
    |> Enum.find(&(&1 not in [nil, ""]))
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

  @doc "The row's value of `field` as a grouping key (`\"direction\"` reads the row direction)."
  def group_key(row, "direction"), do: summary_direction(row)
  def group_key(row, field), do: stable_id_or_nil(row[field]) || normalized_token(row[field])

  # Contact id groupings

  @doc "Ids of `rows`, or the report's `fallback_field` list when there are no rows."
  def contact_ids([], report, fallback_field),
    do: report |> Map.get(fallback_field, []) |> List.wrap() |> sorted_values()

  def contact_ids(rows, _report, _fallback_field),
    do: rows |> Enum.map(&summary_contact_id/1) |> sorted_values()

  @doc "Ids of `rows` grouped by `row_field`, or the report's `fallback_field` map."
  def grouped_contact_ids([], report, fallback_field, _row_field),
    do: report |> Map.get(fallback_field) |> map_value_lists()

  def grouped_contact_ids(rows, _report, _fallback_field, row_field),
    do: rows |> Enum.map(&{group_key(&1, row_field), summary_contact_id(&1)}) |> grouped_ids()

  def contact_ids_by_direction_and_station(rows) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      direction = summary_direction(row)
      station_id = group_key(row, "ground_station_id")
      contact_id = summary_contact_id(row)

      if direction in [nil, ""] or station_id in [nil, ""] or contact_id in [nil, ""] do
        acc
      else
        Map.update(acc, direction, %{station_id => [contact_id]}, fn station_map ->
          Map.update(station_map, station_id, [contact_id], &[contact_id | &1])
        end)
      end
    end)
    |> Map.new(fn {direction, station_map} -> {direction, map_value_lists(station_map)} end)
    |> non_empty_map()
  end

  @doc "`{key, id}` pairs grouped into sorted id lists per key; blank keys and ids dropped."
  def grouped_ids(pairs) do
    pairs
    |> Enum.reject(fn {key, id} -> key in [nil, ""] or id in [nil, ""] end)
    |> Enum.group_by(fn {key, _id} -> key end, fn {_key, id} -> id end)
    |> Map.new(fn {key, ids} -> {key, sorted_values(ids)} end)
    |> non_empty_map()
  end

  @doc "Like `grouped_ids/1`, but counting the distinct ids per key."
  def grouped_counts(pairs) do
    pairs
    |> Enum.reject(fn {key, id} -> key in [nil, ""] or id in [nil, ""] end)
    |> Enum.group_by(fn {key, _id} -> key end, fn {_key, id} -> id end)
    |> Map.new(fn {key, ids} -> {key, ids |> sorted_string_values() |> length()} end)
    |> non_empty_map()
  end

  def id_map_counts(%{} = ids_by_key) do
    ids_by_key
    |> Enum.map(fn {key, ids} -> {to_string(key), ids |> List.wrap() |> sorted_values()} end)
    |> Enum.reject(fn {key, ids} -> key in [nil, ""] or ids in [nil, []] end)
    |> Map.new(fn {key, ids} -> {key, length(ids)} end)
    |> non_empty_map()
  end

  def id_map_counts(_ids_by_key), do: nil

  def map_value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {key, values}, acc ->
      case sorted_string_values(List.wrap(values)) do
        [] -> acc
        values -> Map.put(acc, to_string(key), values)
      end
    end)
    |> non_empty_map()
  end

  def map_value_lists(_value), do: nil

  def nested_map_value_lists(%{} = value_map) do
    value_map
    |> Enum.reduce(%{}, fn {outer_key, inner_map}, acc ->
      case map_value_lists(inner_map) do
        nil -> acc
        values -> Map.put(acc, to_string(outer_key), values)
      end
    end)
    |> non_empty_map()
  end

  def nested_map_value_lists(_value_map), do: nil

  @doc "Encoded, de-duplicated and sorted values without blanks, or nil when none."
  def sorted_values(values) do
    case sorted_string_values(values) do
      [] -> nil
      values -> values
    end
  end

  def explicit_count_map(report, field) do
    case Map.get(report, field) do
      counts when is_map(counts) -> counts
      _counts -> nil
    end
  end

  def non_empty_map(map) when map_size(map) == 0, do: nil
  def non_empty_map(map), do: map

  defp status_contact_ids(report, fallback_field, statuses),
    do: report |> rows_matching_status(statuses) |> contact_ids(report, fallback_field)

  defp status_contact_ids_by_station(report, fallback_fields, statuses) do
    case rows_matching_status(report, statuses) do
      [] ->
        Enum.find_value(fallback_fields, &(report |> Map.get(&1) |> map_value_lists()))

      rows ->
        rows
        |> Enum.map(&{group_key(&1, "ground_station_id"), summary_contact_id(&1)})
        |> grouped_ids()
    end
  end

  defp status_count(report, count_field, counted?) do
    case rows(report) do
      [] -> numeric_report_count(report, count_field)
      rows -> Enum.count(rows, counted?)
    end
  end

  defp rows_matching_status(report, statuses) do
    report
    |> rows()
    |> Enum.filter(fn row ->
      Enum.any?(statuses, fn {field, status} -> normalized_token(row[field]) == status end)
    end)
  end

  defp status_blocked_rows(report), do: report |> rows() |> Enum.filter(&status_blocked_row?/1)

  defp status_blocked_row?(row) do
    case row["allocation_reason"] do
      reason when is_binary(reason) ->
        String.starts_with?(reason, "activity_status_") or
          String.starts_with?(reason, "approval_status_")

      _reason ->
        false
    end
  end

  defp resource_blocked_row?(row), do: is_map(row["source_resource_suppression"])

  defp invalid_contact_input_row?(row), do: row["invalid_contact_input"] == true

  defp duplicate_contact_row?(row) do
    row["duplicate_contact_id_collision"] in [true, "true"] or
      row["allocation_reason"] == "duplicate_contact_id" or
      row["suppressed_reason"] == "duplicate_contact_id"
  end

  defp normalize_status_field(row, field) do
    case Map.get(row, field) do
      value when value in [nil, ""] -> row
      value -> Map.put(row, field, normalized_token(value))
    end
  end

  defp normalize_policy_decision(%{"policy_decision" => %{} = decision} = row) do
    decision =
      decision
      |> ValueEncoding.stringify_keys()
      |> normalize_status_field("classification")

    Map.put(row, "policy_decision", decision)
  end

  defp normalize_policy_decision(row), do: row

  defp stable_id_or_nil(value), do: ValueEncoding.stable_id_or_nil(value)
  defp normalized_token(value), do: ValueEncoding.normalized_token(value)
end
