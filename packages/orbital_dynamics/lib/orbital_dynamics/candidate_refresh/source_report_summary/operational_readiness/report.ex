defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.OperationalReadiness.Report do
  @moduledoc false
  # Values read from one `operational_readiness_report.v1`: its readiness flags, the
  # counts and ids its `evidence` map carries, its gates' analysis modes and
  # resource availability reasons, and its non-passed gates grouped by status and
  # classification. Explicit report fields are used when gates do not provide a value.

  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.EncodedValue
  alias OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common.NormalizedToken

  import OrbitalDynamics.CandidateRefresh.SourceReportSummary.Common,
    only: [
      count_source_report_values: 1,
      merge_count_maps: 1,
      merge_string_list_maps: 1,
      numeric_report_count: 2,
      sorted_string_values: 1
    ]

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

  # Reason id families: the gate field listing the ids, and the reasons kept (nil
  # keeps every reason).
  @reason_ids %{
    resource_availability: {"resource_availability_reason_ids", nil},
    station_availability: {"station_availability_reason_ids", @station_availability_reasons},
    unavailable_resource: {"unavailable_resource_reason_ids", @unavailable_resource_reasons}
  }

  # Non-passed gate id groupings: the gate field grouped by, the report's own ids
  # map and the groups gate rows replace in it.
  @non_passed_groupings %{
    status: {"status", "gate_ids_by_status", ~w(analysis_only blocked review_required)},
    classification:
      {"classification", "gate_ids_by_classification",
       ~w(analysis_only blocked_by_policy operator_review_required)}
  }

  def contract(report) do
    Map.get(report, "source_summary_schema_contract") || Map.get(report, "schema_contract")
  end

  def import_eligible_count(%{"import_eligible" => true}), do: 1
  def import_eligible_count(_report), do: 0

  def import_ineligible_count(%{"import_eligible" => false}), do: 1
  def import_ineligible_count(_report), do: 0

  def flag_count(report, field, expected),
    do: if(Map.get(report, field) == expected, do: 1, else: 0)

  def gate_count(report) do
    case numeric_report_count(report, "gate_count") do
      0 -> length(Map.get(report, "gates", []))
      count -> count
    end
  end

  def count_map(report, field) do
    case Map.get(report, field) do
      %{} = count_map -> count_map
      _value -> %{}
    end
  end

  ## Evidence

  def evidence_count(report, field), do: report |> evidence() |> numeric_report_count(field)

  def evidence_map(report, field), do: report |> evidence() |> count_map(field)

  def evidence_list(report, field), do: report |> evidence() |> Map.get(field) |> list_value()

  defp evidence(report), do: Map.get(report, "evidence", %{})

  ## Gates

  # Gate analysis modes, else the report's own analysis mode or counts (used as given).
  def analysis_mode_counts(report) do
    gate_counts =
      report
      |> Map.get("gates", [])
      |> Enum.filter(&is_map/1)
      |> Enum.map(&Map.get(&1, "analysis_mode"))
      |> count_source_report_values()

    case gate_counts do
      %{} = counts when map_size(counts) > 0 ->
        counts

      _counts ->
        case Map.get(report, "analysis_mode") do
          value when value in [nil, ""] -> Map.get(report, "analysis_mode_counts", %{})
          value -> %{to_string(value) => 1}
        end
    end
  end

  def reason_ids(report, family) do
    {gate_field, reasons} = Map.fetch!(@reason_ids, family)

    gate_ids =
      report
      |> Map.get("gates", [])
      |> Enum.flat_map(fn gate ->
        list_value(Map.get(gate, gate_field)) ++
          Map.keys(Map.get(gate, "resource_availability_reason_counts") || %{})
      end)

    ids =
      gate_ids ++ Map.keys(evidence_map(report, "resource_availability_reason_counts"))

    case reasons do
      nil -> ids
      reasons -> ids |> Enum.map(&NormalizedToken.value/1) |> Enum.filter(&(&1 in reasons))
    end
  end

  # The first non-empty of the evidence station counts, the evidence resource counts
  # and the gates' station counts.
  def station_availability_reason_counts(report) do
    [
      report |> evidence_map("station_availability_reason_counts") |> station_reason_counts(),
      report |> evidence_map("resource_availability_reason_counts") |> station_reason_counts(),
      report
      |> Map.get("gates", [])
      |> Enum.map(&gate_station_reason_counts/1)
      |> merge_count_maps()
    ]
    |> Enum.find(%{}, &(&1 not in [nil, %{}]))
  end

  defp gate_station_reason_counts(%{} = gate) do
    station_counts =
      gate |> Map.get("station_availability_reason_counts") |> station_reason_counts()

    resource_counts =
      gate |> Map.get("resource_availability_reason_counts") |> station_reason_counts()

    if station_counts in [nil, %{}], do: resource_counts || %{}, else: station_counts
  end

  defp gate_station_reason_counts(_gate), do: %{}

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

  ## Gate ids

  def passed_gate_ids(report), do: list(report, "passed_gate_ids")

  # Non-passed gate rows win over the report's own id list, which wins over the raw
  # ids of gate rows without a status.
  def non_passed_gate_ids(report) do
    case report |> non_passed_gates() |> Enum.map(& &1["id"]) |> sorted_string_values() do
      [_id | _ids] = ids ->
        ids

      [] ->
        raw_ids =
          report
          |> Map.get("non_passed_gates", [])
          |> List.wrap()
          |> Enum.filter(&is_map/1)
          |> Enum.map(&Map.get(&1, "id"))

        case list(report, "non_passed_gate_ids") do
          [] -> raw_ids
          ids -> ids
        end
    end
  end

  # Non-passed gate ids grouped by status or classification: the gate rows' groups
  # replace those groups in the report's own ids map.
  def non_passed_gate_ids_by(report, grouping) do
    {gate_field, report_field, row_groups} = Map.fetch!(@non_passed_groupings, grouping)

    case non_passed_gate_ids_by_field(report, gate_field) do
      row_ids when map_size(row_ids) > 0 ->
        report_ids = merge_string_list_maps([count_map(report, report_field)]) || %{}
        merge_string_list_maps([Map.drop(report_ids, row_groups), row_ids])

      _row_ids ->
        count_map(report, report_field)
    end
  end

  def non_passed_gate_ids_for_status(report, status, fallback_field) do
    case non_passed_gate_ids_by_field(report, "status") do
      ids_by_status when map_size(ids_by_status) > 0 -> Map.get(ids_by_status, status, [])
      _ids_by_status -> list(report, fallback_field)
    end
  end

  defp non_passed_gate_ids_by_field(report, field) do
    report
    |> non_passed_gates()
    |> Enum.group_by(& &1[field], & &1["id"])
    |> Map.new(fn {key, ids} -> {key, sorted_string_values(ids)} end)
  end

  # Non-passed gates with an id and status, classified by status when they carry
  # no classification.
  defp non_passed_gates(report) do
    report
    |> Map.get("non_passed_gates", [])
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.flat_map(fn gate ->
      id = gate |> Map.get("id") |> EncodedValue.value()
      status = gate |> Map.get("status") |> EncodedValue.value()

      if id in [nil, ""] or status in [nil, ""] do
        []
      else
        classification =
          gate |> Map.get("classification") |> EncodedValue.value() |> classification(status)

        [%{"id" => id, "status" => status, "classification" => classification}]
      end
    end)
  end

  defp classification(nil, "analysis_only"), do: "analysis_only"
  defp classification(nil, "blocked"), do: "blocked_by_policy"
  defp classification(nil, "review_required"), do: "operator_review_required"
  defp classification(classification, _status), do: classification

  defp list(report, field), do: report |> Map.get(field) |> list_value()

  defp list_value(values) when is_list(values), do: values
  defp list_value(_values), do: []
end
