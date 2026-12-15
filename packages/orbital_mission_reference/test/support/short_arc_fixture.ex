defmodule Orbital.MissionReference.ShortArcFixture do
  @moduledoc false
  alias Orbital.MissionReference.ConstellationScaling

  # These six fixed initial directions put a service window and a reflected-beam
  # crossing inside the 250-second regression interval.
  def inputs! do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6)

    assets =
      Enum.zip_with(mission["assets"], [0, 137, 274, 51, 188, 325], fn asset, phase ->
        asset
        |> Map.delete("initial_state")
        |> Map.merge(%{
          "altitude_km" => 600,
          "local_time_ascending_node_h" => 18,
          "initial_argument_of_latitude_deg" => phase
        })
      end)

    {mission |> Map.delete("constellation") |> Map.put("assets", assets), study}
  end
end
