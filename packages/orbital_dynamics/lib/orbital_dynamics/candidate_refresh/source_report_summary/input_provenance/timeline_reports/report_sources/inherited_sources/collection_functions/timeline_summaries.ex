defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.TimelineSummaries do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_timeline_lifecycle_state_summaries),
    do: &Collect.refresh_reports(:timeline_lifecycle_state, &1)

  def function_for(:source_timeline_dependency_impact_summaries),
    do: &Collect.refresh_reports(:timeline_dependency_impact, &1)

  def function_for(:source_timeline_publication_summaries),
    do: &Collect.refresh_reports(:timeline_publication, &1)

  def function_for(:source_timeline_transition_application_reports),
    do: &Collect.refresh_reports(:timeline_transition_application, &1)
end
