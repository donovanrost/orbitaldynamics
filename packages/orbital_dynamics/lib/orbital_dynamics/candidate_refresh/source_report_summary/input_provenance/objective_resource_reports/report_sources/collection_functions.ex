defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ObjectiveResourceReports.ReportSources.CollectionFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_constraint_reports),
    do: &Collect.refresh_reports(:constraint, &1)

  def function_for(:source_objective_satisfaction_reports),
    do: &Collect.refresh_reports(:objective_satisfaction, &1)

  def function_for(:source_objective_tradeoff_reports),
    do: &Collect.refresh_reports(:objective_tradeoff, &1)

  def function_for(:source_score_term_reports),
    do: &Collect.refresh_reports(:score_term, &1)

  def function_for(:source_resource_projection_reports),
    do: &Collect.refresh_reports(:resource_projection, &1)

  def function_for(:source_resource_filter_reports),
    do: &Collect.refresh_reports(:resource_filter, &1)
end
