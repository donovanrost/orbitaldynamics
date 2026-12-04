defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.ReportCollections do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.OperationalTimeline,
    as: OperationalTimelineSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineDiff,
    as: TimelineDiffSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineIntegrity,
    as: TimelineIntegritySourceReports

  def function_for(:source_operational_timeline_reports),
    do: &OperationalTimelineSourceReports.reports/2

  def function_for(:source_timeline_diff_reports),
    do: &TimelineDiffSourceReports.reports/2

  def function_for(:source_timeline_integrity_reports),
    do: &TimelineIntegritySourceReports.reports/2
end
