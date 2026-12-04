defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.QualityGate.Report do
  @moduledoc false
  # Values read from one `quality_gate_report.v1`. Most values come from the
  # report's map rows when it has any, and from the report's own aggregate fields
  # otherwise; the `list/2` and `id_map/2` readers only read the aggregate fields.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      count_source_report_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1
    ]

  @readiness_levels %{
    "importable" => "import_eligible",
    "review_only" => "operator_review",
    "analysis_only" => "analysis_only",
    "blocked" => "blocked"
  }

  @statuses %{
    "importable" => "passed",
    "review_only" => "review_required",
    "analysis_only" => "analysis_only",
    "blocked" => "blocked"
  }

  @gate_status_count_fields %{
    "passed" => "passed_gate_count",
    "review_required" => "review_gate_count",
    "analysis_only" => "analysis_gate_count",
    "blocked" => "blocked_gate_count"
  }

  @non_passed_statuses ["review_required", "analysis_only", "blocked"]

  @station_availability_reasons ~w(
    ground_station_capacity_zero
    ground_station_reduced_capacity_insufficient
    ground_station_reserved
    ground_station_unavailable
  )

  @unavailable_resource_reasons ~w(
    antenna_unavailable
    payload_unavailable
    spacecraft_degraded_payload_unavailable
    spacecraft_unavailable
  )

  # Reason id families: {report id field, report count field, row id field,
  # row count field, reasons kept (nil keeps every reason)}.
  @reason_ids %{
    resource_availability:
      {"resource_availability_reason_ids", "resource_availability_reason_counts",
       "resource_availability_reason_ids", "resource_availability_reason_counts", nil},
    station_availability:
      {"station_availability_reason_ids", "station_availability_reason_counts",
       "station_availability_reason_ids", "resource_availability_reason_counts",
       @station_availability_reasons},
    unavailable_resource:
      {"unavailable_resource_reason_ids", "unavailable_resource_reason_counts",
       "unavailable_resource_reason_ids", "resource_availability_reason_counts",
       @unavailable_resource_reasons}
  }

  def source_summary_model(report),
    do: Map.get(report, "source_summary_model") || Map.get(report, "model")

  def source_summary_schema_contract(report),
    do: Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")

  ## Row values, falling back to the report's aggregate fields

  def count(report, field) do
    case rows(report) do
      [] -> numeric_report_count(report, field)
      rows -> rows |> Enum.map(&numeric_report_count(&1, field)) |> Enum.sum()
    end
  end

  def count_map(report, field) do
    case rows(report) do
      [] -> id_map(report, field)
      rows -> rows |> Enum.map(&Map.get(&1, field)) |> merge_count_maps()
    end
  end

  def row_list(report, field) do
    case rows(report) do
      [] -> list(report, field)
      rows -> Enum.flat_map(rows, &list(&1, field))
    end
  end

  def row_id_map(report, field) do
    case rows(report) do
      [] -> id_map(report, field)
      rows -> rows |> Enum.map(&Map.get(&1, field)) |> merge_string_list_maps() || %{}
    end
  end

  ## Aggregate fields

  def list(report, field), do: list_value(Map.get(report, field))

  def id_map(report, field) do
    case Map.get(report, field) do
      %{} = map -> map
      _value -> %{}
    end
  end

  ## Resource availability

  # Unlike `count_map/2`, the report's own count map is used as given.
  def reason_counts(report, field) do
    case rows(report) do
      [] -> Map.get(report, field, %{})
      rows -> rows |> Enum.map(&Map.get(&1, field)) |> merge_count_maps()
    end
  end

  def station_availability_reason_counts(report) do
    case rows(report) do
      [] ->
        report
        |> Map.get("station_availability_reason_counts", %{})
        |> station_reason_counts()

      rows ->
        rows
        |> Enum.map(&row_station_reason_counts/1)
        |> merge_count_maps()
    end
  end

  def reason_ids(report, family) do
    {report_ids, report_counts, row_ids, row_counts, reasons} = Map.fetch!(@reason_ids, family)

    ids =
      case rows(report) do
        [] -> context_reason_ids(report, report_ids, report_counts)
        rows -> Enum.flat_map(rows, &context_reason_ids(&1, row_ids, row_counts))
      end

    case reasons do
      nil -> ids
      reasons -> ids |> Enum.map(&NormalizedToken.value/1) |> Enum.filter(&(&1 in reasons))
    end
  end

  defp row_station_reason_counts(%{} = row) do
    station_counts =
      row |> Map.get("station_availability_reason_counts") |> station_reason_counts()

    resource_counts =
      row |> Map.get("resource_availability_reason_counts") |> station_reason_counts()

    if station_counts == %{}, do: resource_counts, else: station_counts
  end

  defp station_reason_counts(%{} = counts) do
    Enum.reduce(counts, %{}, fn {reason, count}, acc ->
      reason = NormalizedToken.value(reason)

      if reason in @station_availability_reasons and is_integer(count) and count > 0 do
        Map.update(acc, reason, count, &(&1 + count))
      else
        acc
      end
    end)
  end

  defp station_reason_counts(_counts), do: %{}

  defp context_reason_ids(%{} = context, id_field, count_field) do
    list_value(Map.get(context, id_field)) ++ Map.keys(Map.get(context, count_field) || %{})
  end

  ## Classification and gates

  def import_classification(report) do
    case rows(report) do
      [] -> Map.get(report, "import_classification")
      rows -> rows |> Enum.map(&Map.get(&1, "status")) |> classification_from_statuses()
    end
  end

  def readiness_level(report) do
    Map.get(@readiness_levels, import_classification(report), Map.get(report, "readiness_level"))
  end

  def status(report) do
    Map.get(@statuses, import_classification(report), Map.get(report, "status"))
  end

  def quality_gate_row_count(report) do
    case rows(report) do
      [] ->
        case numeric_report_count(report, "import_readiness_row_count") do
          0 -> numeric_report_count(report, "gate_count")
          count -> count
        end

      rows ->
        length(rows)
    end
  end

  def gate_count(report) do
    case rows(report) do
      [] -> numeric_report_count(report, "gate_count")
      rows -> length(rows)
    end
  end

  def gate_status_count(report, status) do
    case rows(report) do
      [] -> numeric_report_count(report, Map.fetch!(@gate_status_count_fields, status))
      rows -> Enum.count(rows, &(&1["status"] == status))
    end
  end

  def gate_status_counts(report), do: row_value_counts(report, "status", "gate_status_counts")

  def gate_classification_counts(report),
    do: row_value_counts(report, "classification", "gate_classification_counts")

  # Row counts are used only when some row has an analysis mode.
  def analysis_mode_counts(report) do
    case report |> rows() |> value_counts("analysis_mode") do
      %{} = counts when map_size(counts) > 0 -> counts
      _counts -> id_map(report, "analysis_mode_counts")
    end
  end

  defp row_value_counts(report, row_field, report_field) do
    case rows(report) do
      [] -> id_map(report, report_field)
      rows -> value_counts(rows, row_field) || %{}
    end
  end

  defp value_counts(rows, field),
    do: rows |> Enum.map(&Map.get(&1, field)) |> count_source_report_values()

  defp classification_from_statuses(statuses) do
    cond do
      "blocked" in statuses -> "blocked"
      "analysis_only" in statuses -> "analysis_only"
      "review_required" in statuses -> "review_only"
      true -> "importable"
    end
  end

  ## Gate and row ids by status

  def status_gate_ids(report, status, fallback_field) do
    case gate_ids_by_status(report) do
      %{} = ids_by_status -> list_value(Map.get(ids_by_status, status))
      nil -> list(report, fallback_field)
    end
  end

  def status_row_ids(report, status, fallback_field) do
    case row_ids_by_status(report) do
      %{} = ids_by_status -> list_value(Map.get(ids_by_status, status))
      nil -> list(report, fallback_field)
    end
  end

  def non_passed_gate_count(report) do
    case numeric_report_count(report, "non_passed_gate_count") do
      0 -> length(non_passed_gate_ids(report))
      count -> count
    end
  end

  # Without an ids-by-status map, an explicit non-passed id list wins over the
  # per-status lists.
  def non_passed_gate_ids(report) do
    non_passed_ids(report, gate_ids_by_status(report), "non_passed_gate_ids", fn status ->
      status_gate_ids(report, status, "#{status}_gate_ids")
    end)
  end

  def non_passed_row_ids(report) do
    non_passed_ids(report, row_ids_by_status(report), "non_passed_quality_gate_row_ids", fn
      status -> status_row_ids(report, status, "#{status}_quality_gate_row_ids")
    end)
  end

  defp non_passed_ids(report, ids_by_status, ids_field, status_ids) do
    status_list = fn ->
      @non_passed_statuses |> Enum.flat_map(status_ids) |> sorted_string_values()
    end

    case ids_by_status do
      %{} ->
        status_list.()

      nil ->
        case list(report, ids_field) do
          [] -> status_list.()
          ids -> ids
        end
    end
  end

  defp gate_ids_by_status(report) do
    cond do
      is_map(Map.get(report, "quality_gate_ids_by_status")) ->
        Map.get(report, "quality_gate_ids_by_status")

      is_map(Map.get(report, "gate_ids_by_status")) ->
        Map.get(report, "gate_ids_by_status")

      true ->
        nil
    end
  end

  defp row_ids_by_status(report) do
    case Map.get(report, "quality_gate_row_ids_by_status") do
      %{} = ids_by_status -> ids_by_status
      _value -> nil
    end
  end

  defp rows(report), do: report |> Map.get("rows", []) |> Enum.filter(&is_map/1)

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
