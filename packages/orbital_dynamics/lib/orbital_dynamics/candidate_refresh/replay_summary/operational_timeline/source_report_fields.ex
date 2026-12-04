defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalTimeline.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.OperationalTimeline.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "operational_timeline_report"
  @prefix "source_report_operational_timeline_"

  @pressure_fields ~w(
    branch_local_operational_timeline_pressure branch_local_feedback_pressure
    branch_local_activity_routing_pressure branch_local_integrity_pressure
    branch_local_station_reservation_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"operational_kind_counts", :merge_count_maps, "operational_kind_counts"},
    {"activity_id_counts", :merge_count_maps, "activity_id_counts"},
    {"activity_status_counts", :merge_count_maps, "activity_status_counts"},
    {"approval_status_counts", :merge_count_maps, "approval_status_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"cadence_import_status_counts", :merge_count_maps, "cadence_import_status_counts"}
  ]

  def source_report_summary_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.operational_timeline_report",
        "operational_timeline_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
