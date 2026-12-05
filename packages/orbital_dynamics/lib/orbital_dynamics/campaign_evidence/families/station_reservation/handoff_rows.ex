defmodule OrbitalDynamics.CampaignEvidence.Families.StationReservation.HandoffRows do
  @moduledoc """
  The Cadence import manifest row of a station reservation review row: the station calendar row
  with its own id, import action and source reservation.
  """

  alias OrbitalDynamics.CampaignEvidence.Families.StationCalendar

  @doc "The row spec (see `Orbital.Lineage.Rows`)."
  def spec do
    calendar = StationCalendar.HandoffRows.spec()

    %{
      calendar
      | computed:
          calendar.computed ++
            [
              {"id",
               {:text, ["cadence_import:station_reservation:", {:first, ["id", {:env, :rank}]}]}},
              {"import_action", {:const, "review_station_reservation"}}
            ],
        passthrough: calendar.passthrough ++ ["source_station_reservation"]
    }
  end
end
