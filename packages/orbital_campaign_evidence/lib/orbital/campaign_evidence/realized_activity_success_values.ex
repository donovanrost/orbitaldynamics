defmodule Orbital.CampaignEvidence.RealizedActivitySuccessValues do
  @moduledoc false

  alias Orbital.CampaignEvidence.{
    CommandSuccessValue,
    ContactSuccessValue,
    ManeuverSuccessValue,
    ObservationSuccessValue
  }

  def contact(activity), do: ContactSuccessValue.value(activity)

  def observation(activity), do: ObservationSuccessValue.value(activity)

  def maneuver(activity), do: ManeuverSuccessValue.value(activity)

  def command(activity), do: CommandSuccessValue.value(activity)
end
