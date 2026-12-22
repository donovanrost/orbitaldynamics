defmodule Orbital.MissionAnalysis.SampledScreen do
  @moduledoc """
  The `PairScreen` for surface visibility models: any model whose `pair_screen/0` names this module
  (the reference imaging and illumination models do).

  Rejects a pair when the spacecraft is never above the target's horizon for as long
  as the request lasts at the sampled cadence.
  """
  @behaviour Orbital.MissionAnalysis.PairScreen
  alias Orbital.Astro.Environment.Provider
  alias Orbital.Astro.SphericalScene
  alias Orbital.MissionAnalysis.PairScreen
  alias Orbital.Foundation.Vector3

  # Validate the same environment and state domain used by the full evaluator.
  # On unavailable coverage, fall back so ordinary model errors keep their scope.
  @impl true
  def prepare(asset, %SphericalScene{} = scene) do
    if Provider.deterministic?(scene), do: geometry(asset, scene)
  end

  def prepare(_, _), do: nil

  defp geometry(asset, scene) do
    radius = scene.body.equatorial_radius_km

    Enum.reduce_while(asset.trajectory.states, [], fn state, acc ->
      with {:ok, env} <- SphericalScene.environment_at(scene, state),
           r = Vector3.norm(state.position_km),
           true <- r > radius + 1.0e-6 do
        row =
          {state.epoch.seconds_since_j2000, SphericalScene.fixed(env, state.position_km),
           r * 1.0e-10}

        {:cont, [row | acc]}
      else
        _ -> {:halt, nil}
      end
    end)
    |> case do
      nil -> nil
      rows -> {scene.body, Enum.reverse(rows)}
    end
  end

  @impl true
  def reject({body, rows}, %{segment: nil, subject: target} = request, gap) do
    if PairScreen.module_for(request) == __MODULE__ and is_number(target.altitude_km) do
      {up, origin} = Orbital.Astro.AccessGeometry.site(target, body)
      projection = {up, Vector3.dot(up, origin) - Vector3.norm(origin) * 1.0e-10}

      scan(rows, request, gap, projection, nil, nil, 0)
    end
  end

  def reject(_, _, _), do: nil

  # A sampled window can only span consecutive possibly visible samples.
  # Keep tangent/borderline points. The gap and duration comparisons match
  # the planner exactly, including acceptance at equality.
  defp scan([{t, position, guard_km} | rest], r, gap, projection, first, last, count)
       when t <= r.ends_at_s do
    cond do
      t < r.starts_at_s ->
        scan(rest, r, gap, projection, nil, nil, count)

      above_horizon?(position, guard_km, projection) ->
        start = if last != nil and t - last <= gap, do: first, else: t

        if t - start >= r.duration_s,
          do: nil,
          else: scan(rest, r, gap, projection, start, t, count + 1)

      true ->
        scan(rest, r, gap, projection, nil, nil, count + 1)
    end
  end

  defp scan(_, _, _, _, _, _, count),
    do: %{
      "reason" => "insufficient_possible_sampled_visibility_duration",
      "samples_in_request_window" => count
    }

  defp above_horizon?(position, guard_km, {up, offset}),
    do: Vector3.dot(position, up) >= offset - guard_km
end
