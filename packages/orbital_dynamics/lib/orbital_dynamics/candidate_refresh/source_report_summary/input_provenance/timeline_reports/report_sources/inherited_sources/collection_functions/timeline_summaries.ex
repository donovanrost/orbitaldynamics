defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.TimelineSummaries do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDependencyImpact,
    as: TimelineDependencyImpactSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineLifecycleState,
    as: TimelineLifecycleStateSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelinePublication,
    as: TimelinePublicationSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineTransitionApplication,
    as: TimelineTransitionApplicationSourceReports

  def function_for(:source_timeline_lifecycle_state_summaries),
    do: &TimelineLifecycleStateSourceReports.reports/3

  def function_for(:source_timeline_dependency_impact_summaries),
    do: &TimelineDependencyImpactSourceReports.reports/3

  def function_for(:source_timeline_publication_summaries),
    do: &TimelinePublicationSourceReports.reports/3

  def function_for(:source_timeline_transition_application_reports),
    do: &TimelineTransitionApplicationSourceReports.reports/3
end
