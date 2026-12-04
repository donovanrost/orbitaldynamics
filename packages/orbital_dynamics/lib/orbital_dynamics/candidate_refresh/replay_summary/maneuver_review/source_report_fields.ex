defmodule OrbitalDynamics.CandidateRefresh.ReplaySummary.ManeuverReview.SourceReportFields do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.ReplaySummary.ManeuverReview.Summary
  alias OrbitalDynamics.CandidateRefresh.SourceReportProjection

  @family "maneuver_review_report"
  @prefix "source_report_maneuver_review_"

  @pressure_fields ~w(
    branch_local_maneuver_review_pressure branch_local_maneuver_feedback_pressure
    branch_local_maneuver_routing_pressure branch_local_maneuver_action_pressure
    branch_local_execution_uncertainty_pressure
  )

  @summary_fields [
    {"contract", :field, "contract"},
    {"count", :identity_count, "count"},
    {"row_count", :identity_count, "row_count"},
    {"paths", :identity_field, "paths"},
    {"maneuver_success_feedback_count", :count, "maneuver_success_feedback_count"},
    {"execution_uncertainty_declared_count", :count, "execution_uncertainty_declared_count"},
    {"execution_uncertainty_missing_count", :count, "execution_uncertainty_missing_count"},
    {"input_keys", :merge_string_lists, "input_keys"},
    {"maneuver_id_counts", :merge_count_maps, "maneuver_id_counts"},
    {"required_operator_action_counts", :merge_count_maps, "required_operator_action_counts"}
  ]

  def source_report_fields(source_reports) do
    summary =
      source_reports
      |> Map.get(@family, %{})
      |> Summary.summary(
        "candidate_refresh.source_report_provenance.maneuver_review_report",
        "maneuver_review_source_report_provenance_only"
      )

    @pressure_fields
    |> Map.new(&{@prefix <> &1, Map.get(summary, &1)})
    |> Map.merge(
      SourceReportProjection.project(source_reports, @family, @prefix, @summary_fields)
    )
  end
end
