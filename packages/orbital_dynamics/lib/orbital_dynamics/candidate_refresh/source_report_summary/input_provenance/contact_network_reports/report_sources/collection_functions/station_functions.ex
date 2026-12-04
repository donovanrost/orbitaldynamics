defmodule OrbitalDynamics.CandidateRefresh.SourceReportSummary.InputProvenance.ContactNetworkReports.ReportSources.CollectionFunctions.StationFunctions do
  @moduledoc false

  alias OrbitalDynamics.CandidateRefresh.SourceReports.StationCalendar,
    as: StationCalendarSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.StationReservation,
    as: StationReservationSourceReports

  alias OrbitalDynamics.CandidateRefresh.SourceReports.ProviderCounteroffer,
    as: ProviderCounterofferSourceReports

  def function_for(:source_provider_counteroffer_reports),
    do: &ProviderCounterofferSourceReports.reports/3

  def function_for(:source_station_calendar_reports),
    do: &StationCalendarSourceReports.reports/3

  def function_for(:source_station_reservation_reports),
    do: &StationReservationSourceReports.reports/3
end
