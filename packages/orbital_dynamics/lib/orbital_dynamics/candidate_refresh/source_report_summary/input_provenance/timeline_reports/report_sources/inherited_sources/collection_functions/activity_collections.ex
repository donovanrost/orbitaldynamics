defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.TimelineReports.ReportSources.InheritedSources.CollectionFunctions.ActivityCollections do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_timeline_activity_states),
    do: &Collect.refresh_reports(:timeline_activity_state, &1)

  def function_for(:source_timeline_activity_lifecycle_states),
    do: &Collect.refresh_reports(:timeline_activity_lifecycle_state, &1)

  def function_for(:source_timeline_activity_precondition_summaries),
    do: &Collect.refresh_reports(:timeline_activity_precondition, &1)
end
