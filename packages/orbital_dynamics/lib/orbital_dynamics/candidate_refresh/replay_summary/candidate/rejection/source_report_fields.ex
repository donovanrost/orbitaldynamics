defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.Candidate.Rejection.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.Candidate
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "candidate_rejection_report"
  @prefix "source_report_candidate_rejection_"

  @pressure_fields ~w(
    branch_local_rejection_pressure branch_local_review_pressure
    branch_local_invalid_input_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"rejected_count", :count, "rejected_count"},
    {"reviewable_count", :count, "reviewable_count"},
    {"invalid_candidate_input_count", :count, "invalid_candidate_input_count"},
    {"rejection_reason_counts", :merge_count_maps, "rejection_reason_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"},
    {"candidate_id_counts", :merge_count_maps, "candidate_rejection_candidate_id_counts"},
    {"ground_station_counts", :merge_count_maps, "candidate_rejection_ground_station_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Candidate.rejection(
        "candidate_refresh.source_report_provenance.candidate_rejection_report",
        "candidate_rejection_source_report_provenance_only"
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
