defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineIntegrity.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineIntegrity.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_integrity_report"
  @prefix "source_report_timeline_integrity_"

  @pressure_fields ~w(
    branch_local_timeline_integrity_pressure branch_local_timeline_integrity_review_pressure
    branch_local_dependency_integrity_pressure branch_local_exclusivity_integrity_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"issue_count", :count, "timeline_integrity_issue_count"},
    {"review_count", :count, "timeline_integrity_review_count"},
    {"dependency_issue_count", :count, "dependency_issue_count"},
    {"exclusivity_issue_count", :count, "exclusivity_issue_count"},
    {"status_counts", :merge_count_maps, "timeline_integrity_status_counts"},
    {"issue_type_counts", :merge_count_maps, "timeline_integrity_issue_type_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"review_activity_id_counts", :merge_count_maps, "review_activity_id_counts"},
    {"review_timeline_id_counts", :merge_count_maps, "review_timeline_id_counts"},
    {"missing_dependency_activity_id_counts", :merge_count_maps,
     "missing_dependency_activity_id_counts"},
    {"missing_dependency_timeline_id_counts", :merge_count_maps,
     "missing_dependency_timeline_id_counts"},
    {"exclusivity_violation_activity_id_counts", :merge_count_maps,
     "exclusivity_violation_activity_id_counts"},
    {"exclusivity_violation_timeline_id_counts", :merge_count_maps,
     "exclusivity_violation_timeline_id_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_integrity_report",
        "timeline_integrity_source_report_provenance_only"
      )

    Map.new(@pressure_fields, &{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
