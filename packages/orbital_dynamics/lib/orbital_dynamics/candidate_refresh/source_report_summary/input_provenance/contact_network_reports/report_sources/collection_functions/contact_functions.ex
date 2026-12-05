defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ContactNetworkReports.ReportSources.CollectionFunctions.ContactFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactFilter,
    as: ContactFilterSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContention,
    as: ContactContentionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContentionResolution,
    as: ContactContentionResolutionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntent,
    as: ContactIntentSourceReports

  def function_for(:source_contact_intents),
    do: &ContactIntentSourceReports.reports/2

  def function_for(:source_contact_filter_reports),
    do: &ContactFilterSourceReports.reports/2

  def function_for(:source_link_capacity_reports),
    do: Collect.reports_fun(:link_capacity)

  def function_for(:source_contact_allocation_reports),
    do: Collect.reports_fun(:contact_allocation)

  def function_for(:source_contact_contention_reports),
    do: &ContactContentionSourceReports.reports/2

  def function_for(:source_contact_contention_resolution_reports),
    do: &ContactContentionResolutionSourceReports.reports/2
end
