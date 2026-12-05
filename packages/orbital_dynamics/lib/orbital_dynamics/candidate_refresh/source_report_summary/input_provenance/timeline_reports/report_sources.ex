defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  alias __MODULE__.InheritedSources

  def reports(refresh, :source_timeline_feedback_reports) do
    Collect.refresh_reports(:timeline_feedback, refresh)
  end

  def reports(refresh, source),
    do: InheritedSources.reports(refresh, source)
end
