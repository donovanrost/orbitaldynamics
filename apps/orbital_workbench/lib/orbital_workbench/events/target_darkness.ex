defmodule OrbitalWorkbench.Events.TargetDarkness do
  @moduledoc """
  When each target is dark enough for its requests: the Sun at or below the requests'
  `maximum_target_sun_elevation_deg`. Computed from the mission scene, so it matches the
  planner's darkness check. Targets whose requests have no darkness limit are skipped.
  """
  @behaviour OrbitalWorkbench.Events.Adapter
  alias OrbitalWorkbench.Events
  alias OrbitalWorkbench.Events.SceneSearch

  @impl true
  def type do
    %{
      "id" => "target_darkness",
      "label" => "Target dark",
      "description" => "Sun at or below the request's maximum elevation at the target",
      "shape" => "interval",
      "subject" => "target",
      "category" => "environment",
      "source" => "computed",
      "color" => "night",
      "display" => "condition",
      "limits" => SceneSearch.limits()
    }
  end

  @impl true
  def applies?(%{prepared: prepared}), do: prepared.assets != [] and limited(prepared) != []

  @impl true
  def events(%{prepared: prepared}) do
    # Darkness depends only on time and place; any trajectory supplies the epochs.
    trajectory = hd(prepared.assets).trajectory

    Enum.reduce_while(limited(prepared), {:ok, []}, fn {target, limit, requests}, {:ok, acc} ->
      margin = fn g -> limit - g.target_sun_elevation_deg end

      case SceneSearch.windows(trajectory, prepared.context, target, "target_darkness", margin) do
        {:ok, windows} ->
          events =
            for w <- windows do
              Events.event("target_darkness", %{
                "target" => target.id,
                "start" => w.start,
                "end" => w.end,
                "attrs" => %{
                  "max_sun_elevation_deg" => limit,
                  "requests" => Enum.map(requests, & &1.id),
                  "clipped" => w.clipped
                }
              })
            end

          {:cont, {:ok, acc ++ events}}

        {:error, reason} ->
          {:halt, {:error, {target.id, reason}}}
      end
    end)
  end

  # One search per target and distinct darkness limit among its requests.
  defp limited(prepared) do
    for {target, requests} <- SceneSearch.targets(prepared),
        {limit, group} <-
          Enum.group_by(
            requests,
            &get_in(&1.parameters || %{}, ["maximum_target_sun_elevation_deg"])
          ),
        is_number(limit),
        do: {target, limit, group}
  end
end
