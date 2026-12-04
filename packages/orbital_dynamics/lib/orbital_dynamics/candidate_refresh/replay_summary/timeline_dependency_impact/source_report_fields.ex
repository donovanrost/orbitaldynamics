defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDependencyImpact.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDependencyImpact.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "timeline_dependency_impact_summary"
  @prefix "source_report_timeline_dependency_impact_"

  # Replay summary pressure fields, reported under the prefix.
  @pressure_fields ~w(
    branch_local_timeline_dependency_impact_pressure branch_local_changed_source_pressure
    branch_local_dependency_pressure branch_local_exclusivity_pressure
    branch_local_dependent_activity_pressure branch_local_operator_review_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"source_activity_count", :count, "source_activity_count"},
    {"replacement_activity_count", :count, "replacement_activity_count"},
    {"changed_source_activity_count", :count, "changed_source_activity_count"},
    {"changed_source_timeline_count", :count, "changed_source_timeline_count"},
    {"dependent_activity_count", :count, "dependent_activity_count"},
    {"source_dependent_activity_count", :count, "source_dependent_activity_count"},
    {"replacement_dependent_activity_count", :count, "replacement_dependent_activity_count"},
    {"status_counts", :merge_count_maps, "dependency_impact_status_counts"},
    {"scope_counts", :merge_count_maps, "dependency_impact_scope_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"impacted_source_activity_id_counts", :merge_count_maps,
     "impacted_source_activity_id_counts"},
    {"impacted_source_timeline_id_counts", :merge_count_maps,
     "impacted_source_timeline_id_counts"},
    {"impacted_dependency_activity_id_counts", :merge_count_maps,
     "impacted_dependency_activity_id_counts"},
    {"impacted_dependency_timeline_id_counts", :merge_count_maps,
     "impacted_dependency_timeline_id_counts"},
    {"impacted_exclusive_activity_id_counts", :merge_count_maps,
     "impacted_exclusive_activity_id_counts"},
    {"impacted_exclusive_timeline_id_counts", :merge_count_maps,
     "impacted_exclusive_timeline_id_counts"},
    {"dependent_activity_id_counts", :merge_count_maps, "dependent_activity_id_counts"},
    {"dependent_timeline_id_counts", :merge_count_maps, "dependent_timeline_id_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_dependency_impact_summary",
        "timeline_dependency_impact_source_report_provenance_only"
      )

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
