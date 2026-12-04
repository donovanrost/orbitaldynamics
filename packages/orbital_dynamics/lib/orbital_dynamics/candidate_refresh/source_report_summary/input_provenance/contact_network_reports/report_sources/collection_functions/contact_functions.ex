defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ContactNetworkReports.ReportSources.CollectionFunctions.ContactFunctions do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactAllocation,
    as: ContactAllocationSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactFilter,
    as: ContactFilterSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContention,
    as: ContactContentionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactContentionResolution,
    as: ContactContentionResolutionSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ContactIntent,
    as: ContactIntentSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.LinkCapacity,
    as: LinkCapacitySourceReports

  def function_for(:source_contact_intents),
    do: &ContactIntentSourceReports.reports/3

  def function_for(:source_contact_filter_reports),
    do: &ContactFilterSourceReports.reports/3

  def function_for(:source_link_capacity_reports),
    do: &LinkCapacitySourceReports.reports/3

  def function_for(:source_contact_allocation_reports),
    do: &ContactAllocationSourceReports.reports/3

  def function_for(:source_contact_contention_reports),
    do: &ContactContentionSourceReports.reports/3

  def function_for(:source_contact_contention_resolution_reports),
    do: &ContactContentionResolutionSourceReports.reports/3
end
