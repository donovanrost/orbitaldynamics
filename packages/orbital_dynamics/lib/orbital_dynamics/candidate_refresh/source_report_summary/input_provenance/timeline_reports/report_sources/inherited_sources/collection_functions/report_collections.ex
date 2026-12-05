defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.ReportCollections do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_operational_timeline_reports),
    do: &Collect.refresh_reports(:operational_timeline, &1)

  def function_for(:source_timeline_diff_reports),
    do: &Collect.refresh_reports(:timeline_diff, &1)

  def function_for(:source_timeline_integrity_reports),
    do: &Collect.refresh_reports(:timeline_integrity, &1)
end
