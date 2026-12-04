defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.StorageDownlinkPressure.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.StorageDownlinkPressure.Summary

  @prefix "source_report_storage_downlink_pressure_"

  # Replay summary fields re-exposed as `@prefix <> field`.
  @summary_fields ~w(
    branch_local_storage_downlink_pressure branch_local_storage_pressure
    branch_local_downlink_pressure branch_local_capacity_pack_pressure
    branch_local_downlink_shortfall_pressure branch_local_capacity_adjusted_throughput_pressure
    branch_local_actual_throughput_pressure branch_local_resource_activity_pressure
    capacity_adjusted_throughput_row_count capacity_adjusted_throughput_mb_by_ground_station
    capacity_adjusted_throughput_mb_by_direction
    selected_capacity_adjusted_throughput_mb_by_ground_station
    unused_capacity_adjusted_throughput_mb_by_ground_station
    resource_pressure_station_calendar_provider_ids_by_type
    resource_pressure_station_calendar_provider_entry_ids_by_type
  )

  def source_report_summary_fields(source_reports) do
    summary = Summary.summary(source_reports)
    Map.new(@summary_fields, &{@prefix <> &1, Map.get(summary, &1)})
  end
end
