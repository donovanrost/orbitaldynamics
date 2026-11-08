defmodule OrbitalWorkbench.Events.StationContacts do
  @moduledoc """
  When each spacecraft is above each ground station's minimum elevation: the geometric
  contact windows. Link budgets, antenna slewing and station availability are not applied.
  """
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias OrbitalWorkbench.Events.SceneSearch

  @impl true
  def type do
    %{
      "id" => "station_contact",
      "label" => "Station contact",
      "description" => "Spacecraft above a ground station's minimum elevation",
      "shape" => "interval",
      "subject" => "asset_station",
      "category" => "communications",
      "source" => "computed",
      "color" => "comm",
      "display" => "lane",
      "limits" => SceneSearch.limits() ++ ~w(no_link_budget no_station_availability)
    }
  end

  @impl true
  def applies?(%{prepared: prepared, inputs: inputs}),
    do: prepared.assets != [] and stations(inputs) != []

  @impl true
  def events(%{prepared: prepared, inputs: inputs}) do
    pairs = for asset <- prepared.assets, station <- stations(inputs), do: {asset, station}

    Enum.reduce_while(pairs, {:ok, []}, fn {asset, s}, {:ok, acc} ->
      site =
        OrbitalDynamics.Target.new!(s["id"], s["latitude_deg"] * 1.0, s["longitude_deg"] * 1.0,
          altitude_km: (s["altitude_km"] || 0) * 1.0,
          minimum_elevation_deg: (s["minimum_elevation_deg"] || 5) * 1.0
        )

      margin = fn g -> g.elevation_deg - site.minimum_elevation_deg end

      case SceneSearch.windows(
             asset.trajectory,
             prepared.context,
             site,
             "station_contact",
             margin
           ) do
        {:ok, windows} ->
          events =
            for w <- windows do
              Events.event("station_contact", %{
                "asset" => asset.id,
                "station" => s["id"],
                "start" => w.start,
                "end" => w.end,
                "attrs" => %{
                  "minimum_elevation_deg" => site.minimum_elevation_deg,
                  "clipped" => w.clipped
                }
              })
            end

          {:cont, {:ok, acc ++ events}}

        {:error, reason} ->
          {:halt, {:error, {asset.id, s["id"], reason}}}
      end
    end)
  end

  defp stations(inputs), do: inputs["stations"] || []
end
