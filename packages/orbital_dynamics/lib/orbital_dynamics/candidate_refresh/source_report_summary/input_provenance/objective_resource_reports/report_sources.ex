defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ObjectiveResourceReports.ReportSources do
  @moduledoc false

  alias __MODULE__.CollectionFunctions

  @sources [
    :source_constraint_reports,
    :source_objective_satisfaction_reports,
    :source_objective_tradeoff_reports,
    :source_score_term_reports,
    :source_resource_projection_reports,
    :source_resource_filter_reports
  ]

  def source?(source), do: source in @sources

  def reports(refresh, source) do
    inherited(refresh, CollectionFunctions.function_for(source))
  end

  defp inherited(refresh, reports_fun) do
    reports_fun.(refresh)
  end
end
