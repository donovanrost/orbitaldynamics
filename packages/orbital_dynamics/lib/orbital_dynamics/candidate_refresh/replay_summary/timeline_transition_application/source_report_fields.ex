defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineTransitionApplication.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineTransitionApplication.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_transition_application_report"
  @prefix "source_report_timeline_transition_application_"

  # Replay summary pressure fields, reported under the prefix.
  @pressure_fields ~w(
    branch_local_timeline_transition_application_pressure
    branch_local_selected_activity_pressure branch_local_review_required_pressure
    branch_local_preserved_transition_pressure branch_local_duplicate_identity_pressure
    branch_local_operator_review_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"application_count", :count, "application_count"},
    {"selected_activity_count", :count, "selected_activity_count"},
    {"review_required_count", :count, "review_required_count"},
    {"preserved_source_count", :count, "preserved_source_count"},
    {"recorded_replacement_count", :count, "recorded_replacement_count"},
    {"withheld_review_count", :count, "withheld_review_count"},
    {"duplicate_timeline_identity_count", :count, "duplicate_timeline_identity_count"},
    {"duplicate_source_timeline_identity_count", :count,
     "duplicate_source_timeline_identity_count"},
    {"duplicate_replacement_timeline_identity_count", :count,
     "duplicate_replacement_timeline_identity_count"},
    {"selected_activity_id_counts", :merge_count_maps, "selected_activity_id_counts"},
    {"review_activity_id_counts", :merge_count_maps, "review_activity_id_counts"},
    {"status_counts", :merge_count_maps, "application_status_counts"},
    {"decision_counts", :merge_count_maps, "transition_decision_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"duplicate_timeline_identity_scope_counts", :merge_count_maps,
     "duplicate_timeline_identity_scope_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_transition_application_report",
        "timeline_transition_application_source_report_provenance_only"
      )

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
