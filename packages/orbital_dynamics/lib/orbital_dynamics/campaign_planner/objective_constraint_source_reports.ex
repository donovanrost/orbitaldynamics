defmodule OrbitalDynamics.CampaignPlanner.ObjectiveConstraintSourceReports do
  @moduledoc false

  alias __MODULE__.PressureRows
  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def constraint_reports(mission_state),
    do: SourceEntries.mission_state(:constraint, mission_state)

  def prior_constraint_reports(prior_plan), do: SourceEntries.prior_plan(:constraint, prior_plan)

  def objective_satisfaction_reports(mission_state),
    do: SourceEntries.mission_state(:objective_satisfaction, mission_state)

  def prior_objective_satisfaction_reports(prior_plan),
    do: SourceEntries.prior_plan(:objective_satisfaction, prior_plan)

  def objective_tradeoff_reports(mission_state),
    do: SourceEntries.mission_state(:objective_tradeoff, mission_state)

  def prior_objective_tradeoff_reports(prior_plan),
    do: SourceEntries.prior_plan(:objective_tradeoff, prior_plan)

  def score_term_reports(mission_state),
    do: SourceEntries.mission_state(:score_term, mission_state)

  def prior_score_term_reports(prior_plan), do: SourceEntries.prior_plan(:score_term, prior_plan)

  def pressure_rows(reports), do: PressureRows.pressure_rows(reports)

  def objective_tradeoff_pressure_rows(reports),
    do: PressureRows.objective_tradeoff_pressure_rows(reports)
end
