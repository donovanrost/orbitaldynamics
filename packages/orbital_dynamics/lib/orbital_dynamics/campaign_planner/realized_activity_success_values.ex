defmodule OrbitalDynamics.CampaignPlanner.RealizedActivitySuccessValues do
  @moduledoc false

  alias OrbitalDynamics.CampaignPlanner.{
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
