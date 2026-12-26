defmodule Orbital.MissionAnalysis.Resource.NativeBattery do
  @moduledoc """
  Optional compact finite-Sun battery evaluator. Build with `native/platform/build`
  and load the library without its platform extension on each planning VM.
  Unsupported inputs and unreserved work retain scalar callback order.
  """
  alias Orbital.MissionAnalysis.Native.KernelV11, as: Kernel
  alias Orbital.Foundation.Frame
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray.Drive
  alias Orbital.MissionAnalysis.Resource.{NativeGrid, TerminalBound}
  alias Orbital.MissionAnalysis.Resource.Battery.Bus
  alias Orbital.MissionAnalysis.Budget
  alias Orbital.MissionAnalysis.Screening
  alias Orbital.MissionAnalysis.Resource.{Battery, Generation.SolarArray}

  @doc false
  def prepare(_, %{session: %{generation_session: %{electrical: _, drives: _}}}, _, _, _) do
    Budget.count_stage("electrical_drive_native_declined")
    nil
  end

  def prepare(
        asset,
        %{
          module: Battery,
          session:
            %Battery.Session{
              known_parameters: true,
              generation_module: SolarArray,
              generation_session: %{shadow_model: "finite_sun", unknown_panels: false} = solar
            } = session,
          boundary_status: :complete
        },
        %{resources: %{compact_replay: true}} = policy,
        state_at,
        cache
      ) do
    a = Orbital.Foundation.Epoch.to_seconds(policy.horizon.start)
    b = Orbital.Foundation.Epoch.to_seconds(policy.horizon.stop)

    with true <- Orbital.MissionAnalysis.Native.available?(),
         {^state_at, refinement} <-
           cache[:contact_source] || cache[:idle_battery_source] || cache[:path_source],
         false <- session.storage == :equivalent_circuit and is_map_key(solar, :drives),
         true <- Battery.replay_deterministic?(session),
         {first, last} when first <= a and b <= last <- solar.coverage,
         true <-
           policy.horizon.start.scale == :utc and
             Frame.compatible?(hd(asset.trajectory.states).frame, solar.scene.frame),
         true <-
           solar.input_limit != :null and is_number(solar.irradiance) and
             (is_number(solar.bus_efficiency) or electrical_ready?(solar)),
         # Integer clipping followed by integer bus conversion can produce
         # an integer discharge margin even for nonzero demand.
         false <-
           is_integer(solar.input_limit) and is_integer(solar.bus_efficiency) and
             is_integer(session.discharge_limit),
         %Orbital.Astro.Trajectory{} = trajectory <-
           Screening.trajectory(refinement, asset, solar.scene, a, b) do
      source = Orbital.Astro.Trajectory.handle(trajectory)
      body = solar.scene.body
      c = session.configuration

      model = %{
        radii: {solar.solar_radius * 1.0, body.equatorial_radius_km * 1.0},
        irradiance: solar.irradiance * 1.0,
        distance: optional(solar.reference_distance),
        input_limit: optional(solar.input_limit),
        bus: (solar.bus_efficiency || 1.0) * 1.0,
        capacity: Map.get(c, "capacity_wh", 0.0) * 1.0,
        reserve: Map.get(c, "reserve_wh", 0.0) * 1.0,
        charge: Map.get(c, "charge_efficiency", 0.0) * 1.0,
        discharge: Map.get(c, "discharge_efficiency", 0.0) * 1.0,
        charge_limit: optional(session.charge_limit),
        discharge_limit: optional(session.discharge_limit)
      }

      session =
        if session.circuit,
          do: %{session | circuit: Battery.Circuit.native(session.circuit)},
          else: session

      batch =
        if solar[:shadow] && !solar[:drives] &&
             Enum.all?(solar.shadow.receivers, &(&1.moving == [])) do
          scene = solar.shadow

          Budget.time_stage("shadow_search", fn ->
            panels =
              for p <- scene.receivers, do: {scene.frames[p.id].axes, p.fixed, p.rects, p.bounds}

            cells = Screening.position_cells(refinement, asset, solar.scene)
            {source, model.radii, panels, if(is_binary(cells), do: cells, else: <<>>)}
          end)
        end

      %{source: source, model: model, session: session, shadow_grid: batch}
    else
      _ -> nil
    end
  rescue
    _ in [ArgumentError, ArithmeticError, ErlangError] -> nil
  end

  def prepare(_, _, _, _, _), do: nil

  defp electrical_ready?(%{electrical: %{nodes: [], channels: channels}}),
    do: Enum.all?(channels, fn ch -> Enum.all?(ch.strings, &is_map_key(&1, :i0)) end)

  defp electrical_ready?(_), do: false
  defp optional(nil), do: nil
  defp optional(n), do: n * 1.0

  @doc false
  def advance(ctx, grid, s, {acc, cache}, scalar) do
    {span, n} = Map.fetch!(grid.counts, {s.start, s.stop})
    c = ctx.session.configuration

    if match?(%{"parameters" => %{"sheddable_w" => _}}, s.mode) and
         not match?(%{direct: true}, ctx.session.circuit),
       do: raise(ArgumentError, "sheddable_w requires battery bus")

    result =
      with true <- acc.last == s.start || :timeline,
           :enabled <- Budget.replay_gate(n),
           true <-
             cache.resource.evaluations + n <= cache.resource.policy.max_evaluations || :resource,
           load when is_number(load) and load >= 0 and load <= 1.0e12 <-
             get_in(s.mode, ["parameters", "power_load_w"]),
           phase when is_number(phase) <- c["phase_load_w"][s.phase],
           {:ok, pose} <- panel_pose(s, ctx.session.generation_session, acc.state) do
        state = acc.state
        initial = initial(ctx.session, state)

        loads = {load * 1.0, phase * 1.0}

        if is_map_key(state, "arrays") do
          cone = TerminalBound.probe(ctx, s, pose, grid, acc, load + phase)
          batch(ctx, grid, span, loads, pose, initial, {0, cone, nil})
        else
          Budget.time_stage("battery_kernel", fn ->
            case ctx.session do
              %{storage: :energy, generation_session: %{electrical: array}} ->
                Kernel.electrical_replay(
                  ctx.source,
                  span,
                  grid.edges,
                  {ctx.model, array, shadow(ctx.session.generation_session, s, state)},
                  pose,
                  loads,
                  initial
                )

              %{circuit: %{direct: true}, generation_session: %{electrical: array}} ->
                {cell, values} = initial
                order = Map.get(c, "shed_order", [])
                groups = Bus.loads(c, s.mode["parameters"], load)
                shed = Enum.map(order, &state["shed_by_group_wh"][&1])

                latch =
                  if state["bus"]["segment"] == s.start, do: state["bus"]["latched"], else: 0

                field = %{cell: array.cell, strings: Enum.flat_map(array.channels, & &1.strings)}

                case Kernel.battery_bus(
                       ctx.source,
                       span,
                       grid.edges,
                       {ctx.model, field, shadow(ctx.session.generation_session, s, state)},
                       pose,
                       {(load + phase) * 1.0, groups},
                       {cell, values, latch, shed, state["shed_wh"]}
                     ) do
                  nil -> nil
                  {%{batch: batch} = bus, times, n} -> {Map.put(batch, :bus, {bus, s}), times, n}
                end

              %{storage: :equivalent_circuit, generation_session: %{electrical: array}} ->
                Kernel.electrical_circuit(
                  ctx.source,
                  span,
                  grid.edges,
                  {ctx.model, array, shadow(ctx.session.generation_session, s, state)},
                  pose,
                  loads,
                  initial
                )

              %{storage: :energy} ->
                Kernel.replay(ctx.source, span, grid.edges, ctx.model, pose, loads, initial)

              %{storage: :equivalent_circuit} ->
                Kernel.circuit(ctx.source, span, grid.edges, ctx.model, pose, loads, initial)
            end
          end)
        end
      end

    result =
      case result do
        {batch, [], _} ->
          batch

        {batch, times, partial} ->
          Budget.count_stage("shadow_partial_intervals", partial)
          Budget.count_stage("shadow_native_intervals", batch.count)

          Map.put(
            batch,
            :shadowed,
            Map.new(Enum.zip(ctx.session.generation_session.panels, times), fn {p, t} ->
              {p.id, t}
            end)
          )

        other ->
          other
      end

    {acc, cache, done} = commit(result, acc, cache, s, ctx.session)

    {acc, cache, done, result} =
      case result do
        %{enclosure: floors, loads: {base, extra}} when is_list(floors) ->
          proof = TerminalBound.certify(ctx, grid, acc, base + extra, floors)

          if proof do
            if ctx.tail.audit do
              exact = resume(ctx, grid, s, span, result, acc, floors)
              TerminalBound.audit!(exact, n - done, proof)
            end

            Budget.count_stage("array_tail_avoided", n - done)
            {Map.put(acc, :tail_proof, proof), cache, done, result}
          else
            rest = resume(ctx, grid, s, span, result, acc, nil)
            {next, cache, more} = commit(rest, acc, cache, s, ctx.session)
            {next, cache, done + more, rest}
          end

        _ ->
          {acc, cache, done, result}
      end

    cond do
      done == n ->
        {%{acc | last: s.stop}, cache}

      is_map_key(acc, :tail_proof) ->
        {acc, cache}

      true ->
        if is_map(result) do
          Budget.count_stage("battery_prefix_stop")
          Budget.count_stage("battery_stop_#{result.stop}")
        end

        if is_atom(result), do: Budget.count_stage("battery_gate_#{result}")

        Budget.time_stage("battery_scalar_" <> s.phase, fn ->
          {next, cache} = scalar.(done, {acc, cache})
          Budget.count_stage("battery_intervals_" <> s.phase, next.propagated - acc.propagated)
          {next, cache}
        end)
    end
  end

  defp shadow(%{shadow: scene} = solar, segment, state) do
    fixed =
      case NativeGrid.pose(segment, solar.scene.frame) do
        {:fixed, q} -> SolarArray.body_rotation(q)
        _ -> nil
      end

    panels =
      for p <- scene.receivers, do: {scene.frames[p.id].axes, p.fixed, p.strings, p.bounds}

    wiring =
      for ch <- solar.electrical.channels, s <- ch.strings, do: {s.index, s.cells, s.harness}

    times = for p <- scene.receivers, do: state["shadowed_s"][p.id]
    {fixed, panels, wiring, solar.electrical.cell.rs, scene.rule == "minimum_cell", times}
  end

  defp shadow(_, _, _), do: nil

  defp commit(%{count: k} = summary, acc, cache, s, session) when k > 0 do
    Budget.settle_replay!(k)
    Budget.count_stage("battery_native_" <> s.phase, k)
    {merge(acc, summary, session), update_in(cache.resource.evaluations, &(&1 + k)), k}
  end

  defp commit(_, acc, cache, _, _), do: {acc, cache, 0}

  # The original span owns the uniform tick origin, even on continuation.
  defp resume(ctx, grid, s, span, result, acc, audit) do
    {:ok, pose} = panel_pose(s, ctx.session.generation_session, acc.state)
    initial = {elem(result.energy, 0), result.unserved, result.curtailed}
    batch(ctx, grid, span, result.loads, pose, initial, {result.count, nil, audit})
  end

  defp batch(ctx, grid, span, loads, pose, initial, {skip, cone, audit}) do
    Budget.time_stage("battery_kernel", fn ->
      case Kernel.articulated(
             ctx.source,
             {span, grid.edges, skip},
             ctx.model,
             pose,
             loads,
             initial,
             {cone, audit}
           ) do
        {summary, outputs, reason, floors} ->
          if cone do
            if reason in [:transient, :enclosed],
              do: Budget.count_stage("array_tail_transient", summary.count)

            if is_nil(floors), do: TerminalBound.decline(reason)
          end

          arrays = unpack(ctx.session.generation_session.panels, outputs)
          Map.merge(summary, %{arrays: arrays, enclosure: floors, loads: loads})

        nil ->
          nil
      end
    end)
  end

  @totals ~w(ideal_j_m2 achieved_j_m2 travel_s lag_s singular_s commanded_s joint_limited_s peak_rate_deg_s peak_accel_deg_s2)
  defp unpack(panels, outputs) do
    for {p, {positions, totals}} <- Enum.zip(panels, outputs), positions != [], into: %{} do
      {angles, rates} = Enum.unzip(positions)
      ideal = elem(totals, 0)
      loss = if ideal > 0, do: 1 - elem(totals, 1) / ideal, else: :null
      values = Map.new(Enum.zip(@totals, Tuple.to_list(totals)))

      {p.id,
       Map.merge(values, %{"angles_deg" => angles, "rates_deg_s" => rates, "cosine_loss" => loss})}
    end
  end

  def panel_pose(segment, %{drives: drives} = solar, state) do
    case NativeGrid.pose(segment, solar.scene.frame) do
      {kind, value} when kind in [:fixed, :moving] ->
        r = if kind == :fixed, do: SolarArray.body_rotation(value)

        panels =
          for p <- solar.panels do
            if d = drives[p.id] do
              d = if r, do: Drive.inertial(d, r), else: d
              old = state["arrays"][p.id]
              override = get_in(segment.mode, ["parameters", "array_commands", p.id])

              {action, settings} =
                if override,
                  do: Orbital.Attitude.Articulation.command!(d.joints, override),
                  else: d.command

              js =
                Enum.zip_with(d.joints, settings, fn j, x ->
                  {j.axis, j.lo, j.hi, j.speed, j.accel, x}
                end)

              totals = List.to_tuple(Enum.map(@totals, &Map.fetch!(old, &1)))

              {d.normal, p.effective_area * 1.0, action == :track, js,
               Enum.zip(old["angles_deg"], old["rates_deg_s"]), totals}
            else
              normal =
                if r,
                  do: Orbital.Astro.EarthOrientation.Matrix.rotate(r, p.normal),
                  else: p.normal

              {normal, p.effective_area * 1.0, false, [], [],
               {0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0}}
            end
          end

        {:ok, {panels, if(kind == :moving, do: value)}}

      reason ->
        reason
    end
  end

  def panel_pose(segment, %{electrical: _} = solar, _) do
    case NativeGrid.pose(segment, solar.scene.frame) do
      {:fixed, q} ->
        rotation = SolarArray.body_rotation(q)

        panels =
          Enum.map(
            solar.panels,
            &{Orbital.Astro.EarthOrientation.Matrix.rotate(rotation, &1.normal), &1.area * 1.0}
          )

        {:ok, {panels, nil}}

      {:moving, command} ->
        {:ok, {Enum.map(solar.panels, &{&1.normal, &1.area * 1.0}), command}}

      reason ->
        reason
    end
  end

  def panel_pose(segment, solar, _) do
    case NativeGrid.pose(segment, solar.scene.frame) do
      {:fixed, q} ->
        {:ok, {SolarArray.inertial_panels(solar.panels, q), nil}}

      {:moving, command} ->
        panels = Enum.map(solar.panels, &{&1.normal, &1.effective_area * 1.0})
        {:ok, {panels, command}}

      reason ->
        reason
    end
  end

  @keys ~w(soc polarization_v throughput_ah heat_j curtailed_wh)
  def initial(%{storage: :energy}, s),
    do: {s["energy_wh"] * 1.0, s["unserved_wh"], s["curtailed_wh"]}

  def initial(%{storage: :equivalent_circuit, circuit: c}, s),
    do: {c, List.to_tuple(Enum.map(@keys, &Map.fetch!(s, &1)))}

  def merge(acc, %{shadowed: times} = r, session) do
    acc = merge(acc, Map.delete(r, :shadowed), session)
    put_in(acc.state["shadowed_s"], times)
  end

  def merge(acc, %{bus: {bus, segment}} = r, session) do
    acc = merge(acc, Map.delete(r, :bus), session)
    old = acc.state["bus"]
    order = Map.get(session.configuration, "shed_order", [])

    state = %{
      acc.state
      | "shed_wh" => bus.total,
        "shed_by_group_wh" => Map.new(Enum.zip(order, bus.shed)),
        "bus" => %{
          "segment" => segment.start,
          "latched" => bus.latch,
          "min_v" => min(old["min_v"], bus.min_v),
          "max_v" => if(old["max_v"] == :null, do: bus.max_v, else: max(old["max_v"], bus.max_v))
        }
    }

    margins =
      Enum.reduce(
        [
          {"battery_reserve", bus.reserve_low - session.circuit.reserve, "1"},
          {"battery_bus_load_shed", -bus.worst, "Wh"}
        ],
        acc.margins,
        fn {key, x, unit}, m ->
          Map.update(m, key, %{"margin" => x, "margin_unit" => unit}, fn old ->
            %{old | "margin" => min(old["margin"], x)}
          end)
        end
      )

    acc = %{
      acc
      | state: state,
        margins: margins,
        extrema: put_in(acc.extrema, ["shed_wh", "max"], bus.total)
    }

    if bus.first do
      {a, b, low, amount, groups} = bus.first

      issue =
        if acc.first_issue == :null do
          checks = Bus.checks(low - session.circuit.reserve, 0.0, amount)
          Bus.issue(segment, a, b, checks, Map.new(Enum.zip(order, groups)))
        else
          acc.first_issue
        end

      %{acc | first_issue: issue, statuses: Enum.uniq(["violated" | acc.statuses])}
    else
      acc
    end
  end

  def merge(acc, r, %{storage: :equivalent_circuit, circuit: c}) do
    for {bin, n} <- Enum.zip(~w(0 1 2_8 9_32 over_32), Tuple.to_list(r.histogram)),
        n > 0,
        do: Budget.count_stage("circuit_cv_" <> bin, n)

    for {bin, n} <- Enum.zip(~w(1 2_8 9_32 over_32), Tuple.to_list(r.pieces)),
        n > 0,
        do: Budget.count_stage("circuit_pieces_" <> bin, n)

    state = Map.merge(acc.state, Map.new(Enum.zip(@keys, Tuple.to_list(r.state))))

    extrema =
      Enum.reduce(Enum.with_index(@keys), acc.extrema, fn {key, i}, e ->
        e
        |> update_in([key, "min"], &min(&1, elem(r.low, i)))
        |> update_in([key, "max"], &max(&1, elem(r.high, i)))
      end)

    margins =
      Enum.reduce(
        [
          {"battery_reserve", elem(r.low, 0) - c.reserve, "1"},
          {"battery_discharge_capability", r.capability, "W"},
          {"battery_discharge_temperature", r.temperature_margin, "K"}
        ],
        acc.margins,
        fn
          {_, nil, _}, m ->
            m

          {id, x, unit}, m ->
            Map.update(m, id, %{"margin" => x, "margin_unit" => unit}, fn old ->
              %{old | "margin" => min(old["margin"], x)}
            end)
        end
      )

    %{
      acc
      | state: state,
        extrema: extrema,
        margins: margins,
        propagated: acc.propagated + r.count,
        last: r.last,
        statuses: Enum.uniq(["supported" | acc.statuses])
    }
  end

  def merge(acc, r, %{storage: :energy} = session) do
    c = session.configuration

    energy = fn
      {_, 1} -> acc.state["energy_wh"]
      {_, 2} -> c["capacity_wh"]
      {value, 0} -> value
    end

    low = energy.(r.low)

    state = %{
      "energy_wh" => energy.(r.energy),
      "unserved_wh" => r.unserved,
      "curtailed_wh" => r.curtailed
    }

    state = if is_map_key(r, :arrays), do: Map.put(state, "arrays", r.arrays), else: state

    extrema =
      acc.extrema
      |> update_in(["energy_wh", "min"], &min(&1, low))
      |> update_in(["energy_wh", "max"], &max(&1, energy.(r.high)))
      |> update_in(["curtailed_wh", "max"], &max(&1, r.curtailed))

    margins =
      acc.margins
      |> update_in(["battery_reserve", "margin"], &min(&1, low - c["reserve_wh"]))
      |> update_in(["battery_energy_supply", "margin"], &min(&1, energy.(r.supply)))

    margins =
      if limit = session.discharge_limit do
        margin = limit - max(0, r.deficit)

        Map.update(
          margins,
          "battery_discharge_power",
          %{"margin" => margin, "margin_unit" => "W"},
          fn old ->
            %{old | "margin" => min(old["margin"], margin)}
          end
        )
      else
        margins
      end

    %{
      acc
      | state: state,
        extrema: extrema,
        margins: margins,
        propagated: acc.propagated + r.count,
        last: r.last,
        statuses: Enum.uniq(["supported" | acc.statuses])
    }
  end
end
