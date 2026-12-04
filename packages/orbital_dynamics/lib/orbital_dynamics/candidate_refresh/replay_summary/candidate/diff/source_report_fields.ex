defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Candidate.Diff.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Candidate
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "candidate_diff_report"
  @prefix "source_report_candidate_diff_"

  @pressure_fields ~w(
    branch_local_diff_pressure branch_local_new_candidate_pressure
    branch_local_invalidated_candidate_pressure branch_local_semantic_change_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"retained_candidate_count", :count, "retained_candidate_count"},
    {"new_candidate_count", :count, "new_candidate_count"},
    {"invalidated_candidate_count", :count, "invalidated_candidate_count"},
    {"diff_reason_counts", :merge_count_maps, "diff_reason_counts"},
    {"invalidated_reason_counts", :merge_count_maps, "invalidated_reason_counts"},
    {"semantic_change_reason_counts", :merge_count_maps, "semantic_change_reason_counts"},
    {"changed_field_counts", :merge_count_maps, "candidate_diff_changed_field_counts"},
    {"candidate_id_counts", :merge_count_maps, "candidate_diff_candidate_id_counts"},
    {"ground_station_counts", :merge_count_maps, "candidate_diff_ground_station_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Candidate.diff(
        "candidate_refresh.source_report_provenance.candidate_diff_report",
        "candidate_diff_source_report_provenance_only"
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
