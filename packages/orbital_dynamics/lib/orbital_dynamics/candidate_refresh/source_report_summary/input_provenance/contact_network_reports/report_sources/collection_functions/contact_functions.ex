defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ContactNetworkReports.ReportSources.CollectionFunctions.ContactFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_contact_intents),
    do: &Collect.refresh_reports(:contact_intent, &1)

  def function_for(:source_contact_filter_reports),
    do: &Collect.refresh_reports(:contact_filter, &1)

  def function_for(:source_link_capacity_reports),
    do: &Collect.refresh_reports(:link_capacity, &1)

  def function_for(:source_contact_allocation_reports),
    do: &Collect.refresh_reports(:contact_allocation, &1)

  def function_for(:source_contact_contention_reports),
    do: &Collect.refresh_reports(:contact_contention, &1)

  def function_for(:source_contact_contention_resolution_reports),
    do: &Collect.refresh_reports(:contact_contention_resolution, &1)
end
