defmodule OrbitalWorkbench.Events.TargetVisibility do
  @moduledoc """
  When each spacecraft is above each request target's minimum elevation, from the mission
  scene. Geometry only: lighting, irradiance and tracking limits are not applied here.
  """
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias OrbitalWorkbench.Events.SceneSearch

  @impl true
  def type do
    %{
      "id" => "target_visibility",
      "label" => "Target visible",
      "description" => "Spacecraft above the target's minimum elevation",
      "shape" => "interval",
      "subject" => "asset_target",
      "category" => "geometry",
      "source" => "computed",
      "color" => "geometry",
      "display" => "lane",
      "limits" => SceneSearch.limits()
    }
  end

  @impl true
  def applies?(%{prepared: prepared}),
    do: prepared.assets != [] and SceneSearch.targets(prepared) != []

  @impl true
  def events(%{prepared: prepared}) do
    pairs =
      for asset <- prepared.assets,
          {target, requests} <- SceneSearch.targets(prepared),
          do: {asset, target, requests}

    Enum.reduce_while(pairs, {:ok, []}, fn {asset, target, requests}, {:ok, acc} ->
      margin = fn g -> g.elevation_deg - target.minimum_elevation_deg end

      case SceneSearch.windows(
             asset.trajectory,
             prepared.context,
             target,
             "target_visibility",
             margin
           ) do
        {:ok, windows} ->
          events =
            for w <- windows do
              Events.event("target_visibility", %{
                "asset" => asset.id,
                "target" => target.id,
                "start" => w.start,
                "end" => w.end,
                "attrs" => %{
                  "minimum_elevation_deg" => target.minimum_elevation_deg,
                  "requests" => Enum.map(requests, & &1.id),
                  "clipped" => w.clipped
                }
              })
            end

          {:cont, {:ok, acc ++ events}}

        {:error, reason} ->
          {:halt, {:error, {asset.id, target.id, reason}}}
      end
    end)
  end
end
