defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.CandidateCommandReports.ReportSources.CollectionFunctions do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CommandWindow,
    as: CommandWindowSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ManeuverReview,
    as: ManeuverReviewSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.CandidateOutcome,
    as: CandidateOutcomeSourceReports

  @sources [
    :source_candidate_diff_reports,
    :source_candidate_rejection_reports,
    :source_command_window_reports,
    :source_maneuver_review_reports
  ]

  def source?(source), do: source in @sources

  def function_for(:source_candidate_diff_reports),
    do: &CandidateOutcomeSourceReports.candidate_diff_reports/3

  def function_for(:source_candidate_rejection_reports),
    do: &CandidateOutcomeSourceReports.candidate_rejection_reports/3

  def function_for(:source_command_window_reports),
    do: &CommandWindowSourceReports.reports/3

  def function_for(:source_maneuver_review_reports),
    do: &ManeuverReviewSourceReports.reports/3
end
