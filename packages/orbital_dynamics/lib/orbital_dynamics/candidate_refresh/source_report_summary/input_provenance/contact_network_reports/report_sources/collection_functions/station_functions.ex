defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ContactNetworkReports.ReportSources.CollectionFunctions.StationFunctions do
  @moduledoc false

  alias OrbitalDynamics.CampaignEvidence.Families.Collect

  def function_for(:source_provider_counteroffer_reports),
    do: &Collect.refresh_reports(:provider_counteroffer, &1)

  def function_for(:source_station_calendar_reports),
    do: &Collect.refresh_reports(:station_calendar, &1)

  def function_for(:source_station_reservation_reports),
    do: &Collect.refresh_reports(:station_reservation, &1)
end
