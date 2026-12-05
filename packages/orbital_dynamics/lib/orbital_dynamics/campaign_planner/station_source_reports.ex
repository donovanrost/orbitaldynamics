defmodule OrbitalDynamics.CampaignPlanner.StationSourceReports do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.SourceEntries

  def station_calendar_reports(mission_state),
    do: SourceEntries.mission_state(:station_calendar, mission_state)

  def prior_plan_station_calendar_reports(prior_plan),
    do: SourceEntries.prior_plan(:station_calendar, prior_plan)

  def station_reservation_summaries(mission_state, key),
    do: SourceEntries.summaries(:station_reservation, mission_state, key)
end
