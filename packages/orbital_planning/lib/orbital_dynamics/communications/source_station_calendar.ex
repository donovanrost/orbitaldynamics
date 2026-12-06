defmodule OrbitalDynamics.Communications.SourceStationCalendar do
  @moduledoc """
  Availability evidence carried on a contact row by the station-calendar entries
  (`source_station_calendar_entry`, `source_station_calendar_overlaps`) it was
  matched against.
  """

  @doc "Candidate availability tokens of one source entry, or of a list of them."
  def availability_candidates(sources) when is_list(sources),
    do: Enum.flat_map(sources, &availability_candidates/1)

  def availability_candidates(%{} = source) do
    [
      source["station_availability"],
      source["availability"],
      source["station_calendar_status"],
      source["status"]
    ]
  end

  def availability_candidates(_source), do: []
end
