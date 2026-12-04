defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Constraint.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Constraint.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "constraint_report"
  @prefix "source_report_constraint_"

  # Output suffixes, equal to the replay-summary pressure field names.
  @pressure_fields ~w(
    branch_local_constraint_pressure branch_local_downlink_gap_pressure
    branch_local_resource_margin_pressure branch_local_constraint_routing_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"downlink_gap_row_count", :count, "downlink_gap_row_count"},
    {"resource_margin_row_count", :count, "resource_margin_row_count"},
    {"status_counts", :merge_count_maps, "status_counts"},
    {"ground_station_counts", :merge_count_maps, "ground_station_counts"},
    {"metric_counts", :merge_count_maps, "constraint_metric_counts"},
    {"id_counts", :merge_count_maps, "constraint_id_counts"},
    {"source_activity_id_counts", :merge_count_maps, "source_activity_id_counts"},
    {"resource_counts", :merge_count_maps, "constraint_resource_counts"},
    {"spacecraft_counts", :merge_count_maps, "constraint_spacecraft_counts"}
  ]

  def source_report_fields(source_reports) do
    pressure = source_reports |> Map.get(@family, %{}) |> Summary.pressure_fields()

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
