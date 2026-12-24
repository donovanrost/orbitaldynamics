defmodule Orbital.Attitude.Motion.KeepOut.Planner do
  @moduledoc false
  alias Orbital.Attitude.Motion
  alias Motion.{Envelope, KeepOut}
  alias KeepOut.{Arc, Search}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V

  def run(plan, source, dest, limits, position, retry) do
    if clear_from_ends?(plan, source, dest, limits.keep_out.cones) do
      {:ok, plan}
    else
      constrained(plan, source, dest, limits, position, retry)
    end
  end

  # Each point on a rest-to-rest direct arc is at most half the total
  # rotation from one endpoint. A pair of spherical caps can certify
  # well-separated inertial rules without walking the phase list.
  defp clear_from_ends?(
         %{"brake_s" => b, "ramp_s" => r, "slew_angle_deg" => angle} = plan,
         source,
         dest,
         [%{reference: u} = c]
       )
       when b == 0 and r == 0 and is_tuple(u) do
    pad = angle / 2 + 1.0e-8

    plan["hold_placement"] != "parked" and
      (c.low <= 0 or c.low + pad < 180) and (c.high >= 180 or c.high - pad > 0) and
      caps_clear?(c, u, pad, source, dest)
  end

  defp clear_from_ends?(_, _, _, _), do: false

  defp caps_clear?(c, u, pad, a, b) do
    x = V.dot(Q.rotate(a["quaternion_wxyz"], c.axis), u)
    y = V.dot(Q.rotate(b["quaternion_wxyz"], c.axis), u)

    (c.low <= 0 or max(x, y) < :math.cos((c.low + pad) * :math.pi() / 180) - 1.0e-13) and
      (c.high >= 180 or min(x, y) > :math.cos((c.high - pad) * :math.pi() / 180) + 1.0e-13)
  end

  defp constrained(plan, source, dest, limits, position, retry) do
    parked = plan["hold_placement"] == "parked"

    case assess(plan, source, dest, limits, position) do
      {:infeasible, %{"reason" => reason}}
      when reason in ["search_exhausted", "no_detour_within_window"] and
             parked ->
        with {:ok, alternate} <- retry.(),
             {:ok, result} <- assess(alternate, source, dest, limits, position) do
          evidence = result["keep_out"] || %{"status" => "layout_changed"}
          {:ok, Map.put(result, "keep_out", Map.put(evidence, "park_fallback", reason))}
        end

      result ->
        result
    end
  end

  defp assess(plan, source, dest, limits, position) do
    set = limits.keep_out
    origin = plan["source_epoch_s"]
    points = for p <- [source, dest], do: Arc.point(Q.new!(p["quaternion_wxyz"]), p["epoch_s"])

    ends =
      for p <- plan["phases"],
          p["kind"] in ["brake", "ramp_to_tracking"],
          duration(p) > 0,
          do: Arc.phase(p, origin)

    fixed = check(points, set, "endpoint_in_cone")
    immutable = check(ends, set, "brake_or_ramp_violates")
    state = {plan, [], merge(fixed, immutable)}
    count = if plan["hold_placement"] == "parked", do: 2, else: 1

    {final, changes, ms} =
      Enum.reduce(0..(count - 1), state, fn i, acc ->
        repair(acc, i, limits, position, source, dest)
      end)

    cond do
      is_atom(ms) and changes != [] ->
        refuse(
          plan,
          if(ms == :unknown, do: "cone_provider_unknown", else: "keep_out_inconclusive"),
          %{}
        )

      is_atom(ms) ->
        uncertain(plan, set, ms)

      changes == [] ->
        {:ok, plan}

      true ->
        block = %{
          "status" => "detoured",
          "layout" => layout(plan),
          "routes" => Enum.reverse(changes),
          "clearance_deg" => ms,
          "fixed_required_s" => plan["required_s"],
          "required_s" => final["required_s"]
        }

        Motion.check_torque(
          Map.merge(final, %{"keep_out" => block, "eigenaxis_angle_deg" => plan["slew_angle_deg"]}),
          limits
        )
    end
  catch
    {:reject, reason, details} -> refuse(plan, reason, details)
  end

  defp check(arcs, set, reason) do
    case Arc.check(arcs, set.cones) do
      {:ok, m} -> m
      {:blocked, {c, _, _, _, _}} -> throw({:reject, reason, %{"rule_id" => c.id}})
      other -> other
    end
  end

  defp merge(a, b) when is_map(a) and is_map(b), do: Map.merge(a, b, fn _, x, y -> min(x, y) end)
  defp merge(:unknown, _), do: :unknown
  defp merge(_, :unknown), do: :unknown
  defp merge(_, _), do: :inconclusive

  defp uncertain(plan, set, status) do
    reason = if status == :unknown, do: "cone_provider_unknown", else: "keep_out_inconclusive"

    if set.inconclusive == :defer do
      {:ok, Map.put(plan, "keep_out", %{"status" => "deferred", "reason" => reason})}
    else
      refuse(plan, reason, %{})
    end
  end

  defp refuse(plan, reason, details) do
    {:infeasible,
     plan
     |> Map.take(~w(source_epoch_s destination_epoch_s available_s required_s time_margin_s))
     |> Map.merge(%{
       "reason" => reason,
       "status" => "violated",
       "keep_out" =>
         Map.merge(details, %{"layout" => layout(plan), "status" => "refused", "reason" => reason})
     })}
  end

  defp layout(p), do: p["hold_placement"] || "direct"
  defp duration(p), do: p["ends_after_s"] - p["starts_after_s"]
  defp pose(p), do: Q.new!(p["quaternion_wxyz"])

  defp repair({plan, changes, ms}, i, limits, position, source, dest) do
    phases = plan["phases"]

    index =
      Enum.find_index(phases, fn p ->
        p["kind"] == "slew_accelerate" and (i == 0 or p["leg"] == "from_park")
      end)

    {before, [acc, _, dec, settle | tail]} = Enum.split(phases, index)
    dt = dec["ends_after_s"] - acc["starts_after_s"]
    start = acc["starts_after_s"]
    # Preserve the commanded direction at an exact half-turn.
    r =
      V.scale(
        List.to_tuple(acc["angular_acceleration_inertial_deg_s2"]),
        duration(acc) * (dt - duration(acc))
      )

    arc = Arc.arc(pose(acc), r, start, dt, duration(acc))
    arc = %{arc | origin: plan["source_epoch_s"], stop: dec["ends_after_s"]}
    set = limits.keep_out

    case Arc.check([arc], set.cones) do
      {:ok, m} ->
        {plan, changes, merge(ms, m)}

      {:blocked, obstruction} ->
        front = position == :terminal or acc["leg"] == "to_park"
        slack = slack(plan, limits)

        search =
          KeepOut.measure(set, :search, fn ->
            Search.run(arc, obstruction, pose(settle), slack, front, limits)
          end)

        stats = %{
          "candidates" => search.tried,
          "best_duration_s" => search.fastest || :null,
          "available_s" => dt + slack,
          "best_clearance_deg" => search.margin || :null,
          "rule_id" => elem(obstruction, 0).id
        }

        unless search.best do
          throw(
            {:reject,
             if(search.fits or is_nil(search.fastest),
               do: "search_exhausted",
               else: "no_detour_within_window"
             ), Map.put(stats, "best_failed_rule_id", search.blocker || :null)}
          )
        end

        best = search.best
        extra = best.dt - dt

        commands =
          Search.commands(
            best.legs,
            acc,
            if(front, do: acc["starts_after_s"], else: dec["ends_after_s"] - best.dt)
          )

        phases =
          if front do
            tail = ensure_dwell(tail, extra, plan, limits, settle, :start)
            before ++ commands ++ [shift(settle, extra) | trim(tail, extra, :start)]
          else
            Enum.reverse(before)
            |> ensure_dwell(extra, plan, limits, acc, :end)
            |> trim(extra, :end)
            |> Enum.reverse()
            |> Kernel.++(commands ++ [settle | tail])
          end

        vias = for l <- tl(best.legs), do: Tuple.to_list(l.q)

        change =
          Map.merge(stats, %{
            "vias_wxyz" => vias,
            "leg_count" => length(best.legs),
            "leg" => acc["leg"] || "direct",
            "duration_s" => best.dt
          })

        updated = %{
          plan
          | "phases" => phases,
            "required_s" => plan["required_s"] + extra,
            "time_margin_s" => plan["time_margin_s"] - extra,
            "slew_s" => plan["slew_s"] + extra,
            "slew_angle_deg" =>
              plan["slew_angle_deg"] - arc.angle + Enum.sum_by(best.legs, & &1.angle),
            "peak_rate_deg_s" =>
              Enum.max([
                V.norm(List.to_tuple(dest["angular_velocity_inertial_deg_s"]))
                | Enum.map(phases, fn p ->
                    V.norm(List.to_tuple(p["angular_velocity_inertial_deg_s"]))
                  end)
              ]),
            "max_accel_deg_s2" =>
              Enum.max(
                for p <- phases,
                    p["kind"] == "slew_accelerate",
                    do: V.norm(List.to_tuple(p["angular_acceleration_inertial_deg_s2"]))
              )
        }

        updated =
          if limits[:agility],
            do: wheels(updated, source, dest, limits, acc, best.legs, vias),
            else: updated

        {updated, [change | changes], merge(ms, best.ms)}

      reason ->
        {plan, changes, merge(ms, reason)}
    end
  end

  defp slack(plan, limits) do
    min_dwell =
      case plan["hold_placement"] do
        "parked" ->
          max(limits.wait_policy["minimum_dwell_s"], limits.wait_policy["park_minimum_dwell_s"])

        "in_place_standby" ->
          limits.wait_policy["minimum_dwell_s"]

        _ ->
          0
      end

    max(0, plan["time_margin_s"] - min_dwell)
  end

  defp shift(p, d),
    do: %{
      p
      | "starts_after_s" => p["starts_after_s"] + d,
        "ends_after_s" => p["ends_after_s"] + d
    }

  # Directional wheel limits can make a detour faster. Wait omits a
  # zero-length dwell, so restore its boundary before expanding it.
  defp ensure_dwell(phases, d, %{"hold_placement" => layout}, limits, rest, side)
       when d < 0 and layout in ["parked", "in_place_standby"] do
    {fixed, tail} =
      Enum.split_while(phases, fn p ->
        if side == :start, do: p["kind"] == "ramp_to_tracking", else: p["mode_window"] == "exit"
      end)

    if hd(tail)["mode_window"] == "dwell" do
      phases
    else
      t = if side == :start, do: hd(tail)["starts_after_s"], else: hd(tail)["ends_after_s"]

      dwell =
        Map.merge(rest, %{
          "kind" => "hold",
          "mode_window" => "dwell",
          "mode_name" => limits.wait_policy["hold_mode"],
          "leg" => if(layout == "parked", do: "park", else: "in_place"),
          "starts_after_s" => t,
          "ends_after_s" => t,
          "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
        })

      fixed ++ [dwell | tail]
    end
  end

  defp ensure_dwell(phases, _, _, _, _, _), do: phases

  defp trim(phases, d, _) when d == 0, do: phases

  defp trim([%{"kind" => "ramp_to_tracking"} = p | ps], d, :start) do
    [shift(p, d) | trim(ps, d, :start)]
  end

  defp trim([%{"mode_window" => w} = p | ps], d, side) when w in ["enter", "exit"] do
    [shift(p, if(side == :start, do: d, else: -d)) | trim(ps, d, side)]
  end

  defp trim([%{"kind" => "hold"} = p | ps], d, :start),
    do: [%{p | "starts_after_s" => p["starts_after_s"] + d} | ps]

  defp trim([%{"kind" => "hold"} = p | ps], d, :end),
    do: [%{p | "ends_after_s" => p["ends_after_s"] - d} | ps]

  defp wheels(plan, source, dest, limits, acc, legs, vias) do
    key = acc["leg"]

    park = %{
      "quaternion_wxyz" => get_in(limits, [:wait_policy, "park_quaternion_wxyz"]),
      "angular_velocity_inertial_deg_s" => [0, 0, 0]
    }

    {q0, t0, b} =
      Motion.endpoint_limits(if(key == "from_park", do: park, else: source), limits, :brake)

    {q1, t1, r} =
      Motion.endpoint_limits(if(key == "to_park", do: park, else: dest), limits, :ramp)

    nominal =
      Search.legs([q0 | Enum.map(vias, &Q.new!/1)] ++ [q1], %{
        limits
        | agility: Map.delete(limits.agility, :l)
      })

    base = t0 + t1 + limits.settling_s + Enum.sum_by(nominal, & &1.dt)

    evidence =
      Envelope.evidence(
        limits.agility,
        [b | Enum.map(legs, & &1.evidence)] ++ [r],
        base,
        hd(legs).q
      )

    old = plan["wheel_timing"]

    timing =
      if key in ["to_park", "from_park"] do
        other = old[if(key == "to_park", do: "from_park", else: "to_park")]

        Enum.reduce(
          ~w(momentum_margin_nms torque_margin_nm),
          Map.put(old, key, evidence),
          fn field, m ->
            Map.put(m, field, Enum.zip_with(other[field], evidence[field], &min/2))
          end
        )
        |> Map.put(
          "zero_momentum_required_s",
          old["zero_momentum_required_s"] - old[key]["zero_momentum_required_s"] + base
        )
      else
        switches =
          Enum.sum_by(plan["phases"], fn p ->
            if p["mode_window"] in ["enter", "exit"], do: duration(p), else: 0
          end)

        Map.put(evidence, "zero_momentum_required_s", base + switches)
      end

    Map.put(plan, "wheel_timing", timing)
  end
end
