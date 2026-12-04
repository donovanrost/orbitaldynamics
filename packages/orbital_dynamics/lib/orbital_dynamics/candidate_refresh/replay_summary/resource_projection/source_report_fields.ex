defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceProjection.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceProjection.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "resource_projection_report"
  @prefix "source_report_resource_projection_"

  # Output suffixes, equal to the replay-summary pressure field names.
  @pressure_fields ~w(
    branch_local_resource_projection_pressure branch_local_projected_resource_pressure
    branch_local_invalid_resource_projection_pressure branch_local_activity_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"projected_resource_count", :count, "projected_resource_count"},
    {"source_artifact_type_counts", :merge_count_maps, "source_artifact_type_counts"},
    {"source_flow_summary_model_counts", :merge_count_maps, "source_flow_summary_model_counts"},
    {"invalid_activity_input_count", :count, "invalid_activity_input_count"},
    {"invalid_resource_summary_input_count", :count, "invalid_resource_summary_input_count"},
    {"invalid_activity_input_ids", :merge_string_lists, "invalid_activity_input_ids"},
    {"invalid_resource_summary_input_ids", :merge_string_lists,
     "invalid_resource_summary_input_ids"},
    {"resource_pressure_status_counts", :merge_count_maps, "resource_pressure_status_counts"},
    {"ground_station_counts", :merge_count_maps, "ground_station_counts"},
    {"spacecraft_counts", :merge_count_maps, "resource_projection_spacecraft_counts"},
    {"resource_pressure_type_counts", :merge_count_maps, "resource_pressure_type_counts"},
    {"resource_pressure_activity_id_counts", :merge_count_maps,
     "resource_pressure_activity_id_counts"},
    {"resource_pressure_activity_ids_by_status", :merge_string_list_maps,
     "resource_pressure_activity_ids_by_status"},
    {"resource_pressure_activity_ids_by_type", :merge_string_list_maps,
     "resource_pressure_activity_ids_by_type"},
    {"resource_pressure_activity_ids_by_ground_station", :merge_string_list_maps,
     "resource_pressure_activity_ids_by_ground_station"},
    {"resource_pressure_activity_ids_by_spacecraft", :merge_string_list_maps,
     "resource_pressure_activity_ids_by_spacecraft"},
    {"resource_pressure_direction_counts", :merge_count_maps,
     "resource_pressure_direction_counts"},
    {"resource_pressure_directions", :field, "resource_pressure_directions"},
    {"resource_pressure_activity_ids_by_direction", :merge_string_list_maps,
     "resource_pressure_activity_ids_by_direction"},
    {"resource_pressure_direction_routing", :field, "resource_pressure_direction_routing"},
    {"resource_pressure_ground_station_ids_by_type", :merge_string_list_maps,
     "resource_pressure_ground_station_ids_by_type"},
    {"resource_pressure_source_window_ids_by_status", :merge_string_list_maps,
     "resource_pressure_source_window_ids_by_status"},
    {"resource_pressure_source_window_ids_by_type", :merge_string_list_maps,
     "resource_pressure_source_window_ids_by_type"},
    {"resource_pressure_station_calendar_entry_ids_by_status", :merge_string_list_maps,
     "resource_pressure_station_calendar_entry_ids_by_status"},
    {"resource_pressure_station_calendar_entry_ids_by_type", :merge_string_list_maps,
     "resource_pressure_station_calendar_entry_ids_by_type"},
    {"resource_pressure_station_calendar_provider_ids_by_status", :merge_string_list_maps,
     "resource_pressure_station_calendar_provider_ids_by_status"},
    {"resource_pressure_station_calendar_provider_ids_by_type", :merge_string_list_maps,
     "resource_pressure_station_calendar_provider_ids_by_type"},
    {"resource_pressure_station_calendar_provider_entry_ids_by_status", :merge_string_list_maps,
     "resource_pressure_station_calendar_provider_entry_ids_by_status"},
    {"resource_pressure_station_calendar_provider_entry_ids_by_type", :merge_string_list_maps,
     "resource_pressure_station_calendar_provider_entry_ids_by_type"}
  ]

  def source_report_summary_fields(source_reports) do
    pressure = source_reports |> Map.get(@family, %{}) |> Summary.pressure_fields()

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(pressure, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
