defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.CandidateCommandReports.ReportSources.CollectionFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  @sources [
    :source_candidate_diff_reports,
    :source_candidate_rejection_reports,
    :source_command_window_reports,
    :source_maneuver_review_reports
  ]

  def source?(source), do: source in @sources

  def function_for(:source_candidate_diff_reports),
    do: &Collect.refresh_reports(:candidate_diff, &1)

  def function_for(:source_candidate_rejection_reports),
    do: &Collect.refresh_reports(:candidate_rejection, &1)

  def function_for(:source_command_window_reports),
    do: &Collect.refresh_reports(:command_window, &1)

  def function_for(:source_maneuver_review_reports),
    do: &Collect.refresh_reports(:maneuver_review, &1)
end
