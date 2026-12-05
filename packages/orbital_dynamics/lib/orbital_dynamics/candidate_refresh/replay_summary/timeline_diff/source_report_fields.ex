defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDiff.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection
  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.TimelineDiff.Summary

  @family "timeline_diff_report"
  @prefix "source_report_timeline_diff_"

  @pressure_fields ~w(
    branch_local_timeline_diff_pressure branch_local_duplicate_identity_pressure
    branch_local_removed_activity_pressure branch_local_changed_activity_pressure
    branch_local_activity_routing_pressure branch_local_operator_review_pressure
  )

  # Every replay summary count field is also a `:count` source-report field.
  @count_map_fields [
    {"status_counts", :merge_count_maps, "diff_status_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"duplicate_timeline_identity_scope_counts", :merge_count_maps,
     "duplicate_timeline_identity_scope_counts"},
    {"source_activity_id_counts", :merge_count_maps, "source_activity_id_counts"},
    {"replacement_activity_id_counts", :merge_count_maps, "replacement_activity_id_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.timeline_diff_report",
        "timeline_diff_source_report_provenance_only"
      )

    specs = Enum.map(Summary.count_fields(), &{&1, :count, &1}) ++ @count_map_fields

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(SourceReportProjection.project(source_reports, @family, @prefix, specs))
  end
end
