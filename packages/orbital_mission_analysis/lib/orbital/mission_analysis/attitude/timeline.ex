defmodule Orbital.MissionAnalysis.Attitude.Timeline do
  @moduledoc false
  alias Orbital.Attitude.Motion
  alias Motion.{Wait, Momentum}
  alias Orbital.Foundation.{Epoch, Vector3}

  def initial(i),
    do: %{
      "epoch_s" => Epoch.to_seconds(i.epoch),
      "quaternion_wxyz" => Tuple.to_list(i.quaternion),
      "angular_velocity_inertial_deg_s" => Tuple.to_list(i.angular_velocity_deg_s)
    }

  def acquire(source, a, limits),
    do: Motion.acquire(source, hd(a["attitude_profile"]), limits, a["request_id"])

  def finish(plan, a, policy, id) do
    profile = a["attitude_profile"]
    endpoint = Wait.activity_end(List.last(profile), policy, id, a["request_id"])

    case policy.assets[id] do
      %{agility: %{dependent: true, hardware: s}} ->
        t = external(s, a, policy, id)
        l = List.to_tuple(plan["wheel_timing"]["final_total_inertial_nms"])
        Map.put(endpoint, :momentum, Momentum.track(l, profile, t))

      _ ->
        endpoint
    end
  end

  defp external(s, %{"type" => "momentum_unload"} = a, policy, id) do
    path = policy.path_constraints && policy.path_constraints.assets[id]
    mode = get_in(path, [:activity_modes, a["request_id"]])
    torque = s.unload_modes[mode]

    if torque && get_in(path.modes, [mode, "momentum_unloading"]) == true &&
         Enum.all?(a["attitude_profile"], fn p ->
           p["rate_deg_s"] <= 1.0e-8 and p["accel_deg_s2"] <= 1.0e-8
         end) do
      Vector3.add(s.disturbance, torque)
    else
      s.disturbance
    end
  end

  defp external(s, _, _, _), do: s.disturbance

  def prefix(timeline, policy, id) do
    advance(timeline, initial(policy.assets[id].initial), policy, id)
  end

  # Retain one committed prefix per asset. A matching last booking alone
  # cannot identify the carried momentum after an earlier insertion.
  def cached_prefix(rows, policy, id, cache) do
    prefixes = Map.get(cache, :wheel_prefixes, %{})

    result =
      with {prior, source} <- prefixes[id],
           rest when is_list(rest) <- remainder(prior, rows) do
        advance(rest, source, policy, id)
      else
        _ -> prefix(rows, policy, id)
      end

    case result do
      {:ok, endpoint} ->
        {result, Map.put(cache, :wheel_prefixes, Map.put(prefixes, id, {rows, endpoint}))}

      _ ->
        {result, cache}
    end
  end

  defp remainder([], rows), do: rows
  defp remainder([a | prior], [a | rows]), do: remainder(prior, rows)
  defp remainder(_, _), do: nil

  defp advance(timeline, start, policy, id) do
    limits = policy.assets[id]

    Enum.reduce_while(timeline, {:ok, start}, fn a, {:ok, source} ->
      case acquire(source, a, limits) do
        {:ok, plan} -> {:cont, {:ok, finish(plan, a, policy, id)}}
        other -> {:halt, other}
      end
    end)
  end

  def summarize(%{"horizon_coverage" => %{"assets" => assets}} = report, policy) do
    if Enum.any?(policy.assets, fn {_, a} -> Map.has_key?(a, :agility) end) do
      terminals =
        for {id, row} <- assets,
            p = row["terminal_motion"],
            do: Map.put(p, "asset_id", id)

      changes =
        for p <- report["transitions"] ++ Enum.sort_by(terminals, & &1["asset_id"]),
            t = p["wheel_timing"],
            abs(t["duration_change_s"]) > 1.0e-12 do
          %{
            "asset_id" => p["asset_id"],
            "to_activity_id" => p["to_activity_id"] || :null,
            "destination_epoch_s" => p["destination_epoch_s"],
            "duration_change_s" => t["duration_change_s"]
          }
        end

      Map.put(report, "wheel_timing_changes", changes)
    else
      report
    end
  end

  def summarize(report, _policy), do: report
end
