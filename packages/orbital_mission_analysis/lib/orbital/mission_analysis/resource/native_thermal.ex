defmodule Orbital.MissionAnalysis.Resource.NativeThermal do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Budget, Native, Screening}

  alias Orbital.MissionAnalysis.Resource.{
    NativeBattery,
    NativeGrid,
    Generation.SolarArray,
    ThermalNetwork
  }

  alias ThermalNetwork.{Config, Limits}
  alias Orbital.Foundation.{Epoch, Frame}

  def prepare(
        %{session: %{battery: %{session: %{generation_session: %{electrical: _}}}}},
        _,
        _,
        _,
        _
      ) do
    Budget.count_stage("electrical_thermal_native_declined")
    nil
  end

  def prepare(
        %{session: s, boundary_status: :complete},
        asset,
        %{resources: %{compact_replay: true}} = policy,
        state_at,
        cache
      ) do
    with true <- Native.available?() and ThermalNetwork.replay_deterministic?(s),
         false <- is_map_key(s, :drives),
         false <- s.analytic,
         {:ok, battery} <- battery(s, asset, policy, state_at, cache),
         {:ok, source, frame, radii} <- source(s, battery, asset, policy, state_at, cache) do
      %{s: s, battery: battery, source: source, frame: frame, radii: radii}
    else
      _ -> nil
    end
  end

  def prepare(_, _, _, _, _), do: nil

  defp battery(%{battery: b}, asset, policy, state_at, cache) do
    with false <- Map.has_key?(b.initial, "arrays"),
         %{} = ctx <- NativeBattery.prepare(asset, b, policy, state_at, cache),
         do: {:ok, ctx}
  end

  defp battery(_, _, _, _, _), do: {:ok, nil}

  defp source(s, %{} = b, _, _, _, _) do
    solar = b.session.generation_session
    keys = [:scene, :shadow_model, :solar_radius, :solar_distance]

    if not Map.has_key?(s, :illumination) or
         Map.take(s.illumination, keys) === Map.take(solar, keys),
       do: {:ok, b.source, solar.scene.frame, b.model.radii}
  end

  defp source(s, nil, _, _, _, _) when not is_map_key(s, :illumination), do: {:ok, nil, nil, nil}

  defp source(s, nil, asset, policy, state_at, cache) do
    a = Epoch.to_seconds(policy.horizon.start)
    b = Epoch.to_seconds(policy.horizon.stop)

    with %{shadow_model: "finite_sun", coverage: {lo, hi}, scene: scene} when lo <= a and hi >= b <-
           s.illumination,
         true <-
           policy.horizon.start.scale == :utc and
             Frame.compatible?(hd(asset.trajectory.states).frame, scene.frame),
         {^state_at, refinement} <-
           cache[:contact_source] || cache[:idle_battery_source] || cache[:path_source],
         %Orbital.Astro.Trajectory{} = traj <-
           Screening.trajectory(refinement, asset, scene, a, b) do
      {:ok, Orbital.Astro.Trajectory.handle(traj), scene.frame,
       {s.illumination.solar_radius * 1.0, scene.body.equatorial_radius_km * 1.0}}
    end
  end

  def advance(ctx, grid, seg, pair, scalar), do: batch(ctx, grid, seg, pair, scalar, 0, 8)

  defp batch(ctx, grid, seg, {acc, cache}, scalar, skip, attempts) do
    {span, n} = Map.fetch!(grid.counts, {seg.start, seg.stop})
    cost = if ctx.battery, do: 2, else: 1
    s = ctx.s

    result =
      with true <- skip > 0 or acc.last == seg.start,
           :enabled <- Budget.replay_gate(cost * (n - skip)),
           true <-
             cache.resource.evaluations + cost * (n - skip) <=
               cache.resource.policy.max_evaluations,
           {:ok, nodes, active} <- Config.inputs(s, seg.mode, seg.phase),
           {kind, pose} when kind in [:fixed, :moving] <-
             if(ctx.frame, do: NativeGrid.pose(seg, ctx.frame), else: {:fixed, nil}),
           {:ok, battery} <- electrical(ctx.battery, seg, acc.state) do
        net =
          parameters(s, nodes, active, seg.mode["name"], ctx.radii, if(kind == :fixed, do: pose))

        bounds =
          for n <- s.nodes do
            prior = get_in(acc.state, ["thermal_history", n.id, "limits"]) || %{}

            for {key, sign, value} <- Limits.bounds(n, n.id in active) do
              old = prior[key]

              {sign * 1.0, value * 1.0, old["outside_s"] || 0.0,
               is_number(old["first_crossing_s"])}
            end
          end

        net =
          Map.merge(net, %{
            circuit:
              if(ctx.battery && ctx.battery.session.circuit,
                do:
                  Tuple.insert_at(
                    NativeBattery.initial(ctx.battery.session, acc.state),
                    2,
                    s.battery_node
                  )
              ),
            bounds: bounds,
            skip: skip,
            continuing_reserve: continuing_reserve?(ctx, acc)
          })

        state =
          {Enum.map(s.ids, &acc.state["temperature_k"][&1]),
           Enum.map(s.heaters, &acc.state["heaters"][&1.id]), acc.state["heater_energy_j"]}

        summary =
          Budget.time_stage("thermal_kernel", fn ->
            Native.KernelV11.thermal(
              ctx.source,
              span,
              grid.edges,
              net,
              if(kind == :moving, do: pose),
              battery,
              state
            )
          end)

        {summary, active}
      end

    {acc, cache, k} =
      case result do
        {%{count: k} = r, active} when k > 0 ->
          Budget.settle_replay!(cost * k)
          Budget.count_stage("thermal_native", k)
          Budget.count_stage("thermal_native_dense", r.dense_count)
          Budget.count_stage("thermal_retries", r.retries)
          Budget.count_stage("thermal_native_below_reserve", r.below_reserve)
          Budget.count_stage("thermal_eclipse_heating", r.eclipse_heating)
          {merge(acc, r, s, active), update_in(cache.resource.evaluations, &(&1 + cost * k)), k}

        _ ->
          {acc, cache, 0}
      end

    k = k + skip

    if k == n do
      {%{acc | last: seg.stop}, cache}
    else
      reason =
        case result do
          {%{stop: stop}, _} -> Atom.to_string(stop)
          {nil, _} -> "geometry"
          _ -> "eligibility"
        end

      Budget.count_stage("thermal_fallback_" <> reason <> "_" <> seg.phase)
      # Capture the actual issue with the ordinary evidence path. Resume on
      # the original grid, bounded to avoid quadratic work on repeated stops.
      if attempts > 0 and k + 1 < n and reason in ["battery_check", "dense_limit"] do
        pair =
          {next, _} =
          Budget.time_stage("thermal_edge_" <> reason, fn ->
            scalar.({:one, k}, {acc, cache})
          end)

        cond do
          next.uncovered != [] -> pair
          reason == "battery_check" and not continuing_reserve?(ctx, next) -> scalar.(k + 1, pair)
          true -> batch(ctx, grid, seg, pair, scalar, k + 1, attempts - 1)
        end
      else
        scalar.(k, {acc, cache})
      end
    end
  end

  defp continuing_reserve?(%{battery: nil}, _), do: false

  defp continuing_reserve?(%{battery: %{session: %{storage: :equivalent_circuit}}}, _), do: false

  defp continuing_reserve?(ctx, acc) do
    acc.first_issue != :null and "violated" in acc.statuses and
      acc.state["energy_wh"] < ctx.battery.model.reserve and
      acc.margins["battery_reserve"]["margin"] < 0 and
      acc.margins["battery_energy_supply"]["margin"] >= 0
  end

  defp electrical(nil, _, _), do: {:ok, nil}

  defp electrical(b, seg, state) do
    with load when is_number(load) and load >= 0 and load <= 1.0e12 <-
           get_in(seg.mode, ["parameters", "power_load_w"]),
         phase when is_number(phase) <- b.session.configuration["phase_load_w"][seg.phase],
         {:ok, {panels, _}} <- NativeBattery.panel_pose(seg, b.session.generation_session, state) do
      {:ok,
       {b.model, panels, {load * 1.0, phase * 1.0},
        if(b.session.circuit, do: {0.0, 0.0, 0.0}, else: NativeBattery.initial(b.session, state))}}
    end
  end

  def parameters(s, nodes, active, mode, radii, q) do
    rotation = if q, do: SolarArray.body_rotation(q)

    surfaces =
      Enum.zip_with(Map.get(s, :surfaces, []), Map.get(s, :props, []), fn {axis, w},
                                                                          {i, a, ir, r, space} ->
        n =
          if rotation,
            do: Orbital.Astro.EarthOrientation.Matrix.rotate(rotation, axis),
            else: axis

        {i, n, w, a, ir, r, space}
      end)

    limits =
      for n <- s.nodes do
        [lo, hi] = n.limits[if(n.id in active, do: "operating", else: "survival")]
        {lo * 1.0, hi * 1.0}
      end

    heaters =
      for h <- s.heaters, do: {h.index, h.on, h.off, h.power, is_nil(h.modes) or mode in h.modes}

    %{
      nodes: nodes,
      limits: limits,
      edges: s.edges,
      heaters: heaters,
      surfaces: surfaces,
      radii: radii,
      tolerance: s.tolerance,
      budget: s.budget
    }
  end

  defp merge(acc, r, s, active) do
    rows =
      Enum.zip_with([s.nodes, r.lows, r.highs, r.low_dense, r.high_dense, r.outside], fn [
                                                                                           n,
                                                                                           lo,
                                                                                           hi,
                                                                                           low_dense,
                                                                                           high_dense,
                                                                                           durations
                                                                                         ] ->
        bounds = Limits.bounds(n, n.id in active)

        totals =
          Enum.zip_with(bounds, durations, fn {key, _, _}, seconds -> {key, seconds} end)
          |> Map.new()

        {n.id, lo, hi, {low_dense, high_dense}, bounds, totals}
      end)

    {checks, history, limiting} = Limits.summarize(rows, acc.last, acc.state["thermal_history"])
    state = acc.state

    statuses =
      cond do
        r.violated == r.count -> Enum.uniq(["violated" | acc.statuses])
        r.last_violated -> ["violated", "supported"]
        true -> Enum.uniq(["supported" | acc.statuses])
      end

    acc =
      if battery = r.battery || r.circuit do
        NativeBattery.merge(acc, battery, s.battery.session)
      else
        %{acc | last: r.last, propagated: acc.propagated + r.count}
      end

    state =
      Map.merge(state, acc.state)
      |> Map.merge(%{
        "temperature_k" => Map.new(Enum.zip(s.ids, r.temperatures)),
        "heaters" => Map.new(Enum.zip(Enum.map(s.heaters, & &1.id), r.latches)),
        "thermal_history" => history,
        "limiting_node" => limiting,
        "heater_energy_j" => r.joules,
        "solver_retries" => state["solver_retries"] + r.retries
      })

    margins =
      Enum.reduce(checks, acc.margins, fn c, m ->
        Map.update(m, c.id, %{"margin" => c.margin, "margin_unit" => "K"}, fn old ->
          %{old | "margin" => min(old["margin"], c.margin)}
        end)
      end)

    extrema =
      Enum.reduce(~w(heater_energy_j solver_retries), acc.extrema, fn key, e ->
        put_in(e, [key, "max"], state[key])
      end)

    %{
      acc
      | state: state,
        extrema: extrema,
        margins: margins,
        statuses: statuses
    }
  end
end
