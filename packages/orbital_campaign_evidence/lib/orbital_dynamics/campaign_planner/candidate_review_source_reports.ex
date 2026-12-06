defmodule OrbitalDynamics.CampaignPlanner.CandidateReviewSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def candidate_diff_reports(mission_state),
    do: SourceEntries.mission_state(:candidate_diff, mission_state)

  def candidate_rejection_reports(mission_state),
    do: SourceEntries.mission_state(:candidate_rejection, mission_state)

  def candidate_diff_pressure_rows(reports),
    do: PressureRows.candidate_diff_pressure_rows(reports)

  def candidate_rejection_pressure_rows(reports),
    do: PressureRows.candidate_rejection_pressure_rows(reports)

  def candidate_diff_replacement_rows(report),
    do: PressureRows.candidate_diff_replacement_rows(report)
end
