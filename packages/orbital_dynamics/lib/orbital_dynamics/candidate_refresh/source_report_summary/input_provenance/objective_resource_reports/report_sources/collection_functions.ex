defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ObjectiveResourceReports.ReportSources.CollectionFunctions do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Constraint,
    as: ConstraintSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Objective,
    as: ObjectiveSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.Resource,
    as: ResourceSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ScoreTerm,
    as: ScoreTermSourceReports

  def function_for(:source_constraint_reports),
    do: &ConstraintSourceReports.reports/2

  def function_for(:source_objective_satisfaction_reports),
    do: &ObjectiveSourceReports.objective_satisfaction_reports/2

  def function_for(:source_objective_tradeoff_reports),
    do: &ObjectiveSourceReports.objective_tradeoff_reports/2

  def function_for(:source_score_term_reports),
    do: &ScoreTermSourceReports.reports/2

  def function_for(:source_resource_projection_reports),
    do: &ResourceSourceReports.resource_projection_reports/2

  def function_for(:source_resource_filter_reports),
    do: &ResourceSourceReports.resource_filter_reports/2
end
