defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources do
  @moduledoc false

  alias __MODULE__.InheritedSources

  alias OrbitalDynamics.CandidateRefresh.SourceReports.TimelineFeedback,
    as: TimelineFeedbackSourceReports

  def reports(refresh, :source_timeline_feedback_reports) do
    TimelineFeedbackSourceReports.reports(refresh)
  end

  def reports(refresh, source),
    do: InheritedSources.reports(refresh, source)
end
