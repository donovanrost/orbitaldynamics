defmodule OrbitalWorkbench.Events.EquatorCrossings do
  @moduledoc """
  Geocentric equator crossings per spacecraft. Northbound crossings (ascending nodes of the
  ground track) also number the orbits on the timeline.
  """
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias Orbital.Events.Events.Products

  @impl true
  def type do
    %{
      "id" => "equator_crossing",
      "label" => "Equator crossing",
      "description" =>
        "Ground track crosses the equator, northbound (ascending) or southbound (descending)",
      "shape" => "instant",
      "subject" => "asset",
      "category" => "orbit",
      "source" => "computed",
      "color" => "orbit",
      "display" => "marker",
      "limits" => Events.limits(Products.capabilities(:latitude_crossing).known_limits),
      "roles" => %{"orbit_counter" => "northbound"}
    }
  end

  @impl true
  def applies?(%{prepared: prepared}), do: prepared.assets != []

  @impl true
  def events(%{prepared: prepared}) do
    Enum.reduce_while(prepared.assets, {:ok, []}, fn asset, {:ok, acc} ->
      case Products.crossing(asset.trajectory, crossing: :latitude, latitude_deg: 0) do
        {:ok, crossings} ->
          events =
            for c <- crossings,
                # A crossing at the very first sample is the search boundary, not a detected root.
                (direction = c.metadata[:crossing_direction]) in [:northbound, :southbound] do
              Events.event("equator_crossing", %{
                "asset" => asset.id,
                "start" => Orbital.Foundation.Epoch.to_seconds(c.starts_at),
                "direction" => to_string(direction),
                "uncertainty_s" => c.metadata[:event_time_tolerance_s]
              })
            end

          {:cont, {:ok, acc ++ events}}

        {:error, reason} ->
          {:halt, {:error, {asset.id, reason}}}
      end
    end)
  end
end
