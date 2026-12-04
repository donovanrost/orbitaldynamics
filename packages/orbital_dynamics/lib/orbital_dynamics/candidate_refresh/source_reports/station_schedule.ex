defmodule OrbitalDynamics.CandidateRefresh.SourceReports.StationSchedule do
  @moduledoc false

  # Station calendar and station reservation reports of a candidate refresh,
  # each `{path, report}` (see ContactNetworkCollection).

  alias OrbitalDynamics.CandidateRefresh.SourceReports.StationCalendar
  alias OrbitalDynamics.CandidateRefresh.SourceReports.StationReservation

  defdelegate station_calendar_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: StationCalendar,
    as: :reports

  defdelegate station_reservation_reports(refresh, source_result_artifacts_fun, inherit_fun),
    to: StationReservation,
    as: :reports
end
