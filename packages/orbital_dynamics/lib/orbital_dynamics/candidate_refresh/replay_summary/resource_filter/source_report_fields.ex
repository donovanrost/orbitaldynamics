defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceFilter.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ResourceFilter
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "resource_filter_report"
  @prefix "source_report_resource_filter_"

  # Replay summary pressure fields, reported under the prefix.
  @pressure_fields ~w(
    branch_local_resource_filter_pressure branch_local_candidate_suppression_pressure
    branch_local_invalid_resource_summary_pressure branch_local_resource_blocking_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"suppressed_candidate_count", :count, "suppressed_candidate_count"},
    {"invalid_resource_summary_input_count", :count, "invalid_resource_summary_input_count"},
    {"invalid_resource_summary_input_ids", :merge_string_lists,
     "invalid_resource_summary_input_ids"},
    {"suppressed_reason_counts", :merge_count_maps, "suppressed_reason_counts"},
    {"candidate_ids_by_suppressed_reason", :merge_string_list_maps,
     "candidate_ids_by_suppressed_reason"},
    {"spacecraft_counts", :merge_count_maps, "resource_filter_spacecraft_counts"},
    {"candidate_ids_by_spacecraft", :merge_string_list_maps, "candidate_ids_by_spacecraft"},
    {"resource_counts", :merge_count_maps, "resource_filter_resource_counts"},
    {"candidate_ids_by_resource", :merge_string_list_maps, "candidate_ids_by_resource"},
    {"blocking_dimension_counts", :merge_count_maps, "resource_filter_blocking_dimension_counts"},
    {"candidate_ids_by_blocking_dimension", :merge_string_list_maps,
     "candidate_ids_by_blocking_dimension"},
    {"direction_counts", :merge_count_maps, "direction_counts"},
    {"directions", :field, "directions"},
    {"candidate_ids_by_direction", :merge_string_list_maps, "candidate_ids_by_direction"},
    {"direction_routing", :field, "direction_routing"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> ResourceFilter.summary(
        "candidate_refresh.source_report_provenance.resource_filter_report",
        "resource_filter_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
  end

  def source_report_summary_fields(source_reports) do
    source_reports
    |> source_report_fields()
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
