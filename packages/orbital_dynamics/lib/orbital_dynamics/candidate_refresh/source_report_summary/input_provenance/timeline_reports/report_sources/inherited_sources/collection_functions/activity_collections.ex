defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.ActivityCollections do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityLifecycleState,
    as: TimelineActivityLifecycleStateSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityPrecondition,
    as: TimelineActivityPreconditionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineActivityState,
    as: TimelineActivityStateSourceReports

  def function_for(:source_timeline_activity_states),
    do: &TimelineActivityStateSourceReports.reports/3

  def function_for(:source_timeline_activity_lifecycle_states),
    do: &TimelineActivityLifecycleStateSourceReports.reports/3

  def function_for(:source_timeline_activity_precondition_summaries),
    do: &TimelineActivityPreconditionSourceReports.reports/3
end
