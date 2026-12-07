defmodule Orbital.ReplanningEvidence.RealizedActivitySuccessValues do
  @moduledoc false

  alias Orbital.ReplanningEvidence.{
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
