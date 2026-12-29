defmodule Orbital.Attitude.Motion.KeepOut.Search do
  @moduledoc false
  alias Orbital.Attitude.Motion
  alias Motion.KeepOut.Arc
  alias Motion.{Agility, Envelope}
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @single_cap 16
  @pair_cap 24

  def run(arc, obstruction, target, slack, front, limits) do
    # Preserve arbitrary-precision comparisons in the scalar directional path.
    exact = fn n -> not is_integer(n) or abs(n) < 9_007_199_254_740_992 end

    if exact.(limits.max_rate_deg_s) and exact.(limits.max_accel_deg_s2) and
         !Map.has_key?(limits, :rigid_body) and
         Enum.all?(limits.keep_out.cones, &is_tuple(&1.reference)) do
      static(arc, obstruction, target, slack, front, limits)
    else
      visit_routes(arc, obstruction, target, slack, front, limits)
    end
  end

  defp static(arc, {c, u, _, travel, _}, target, slack, front, limits) do
    cones = [c | List.delete(limits.keep_out.cones, c)]
    caps = {limits.max_rate_deg_s * 1.0, limits.max_accel_deg_s2 * 1.0}
    m = limits[:agility]

    model =
      cond do
        is_nil(m) -> nil
        Envelope.directional?(m) -> {m.regions, m.caps}
        true -> {Envelope.hardware(m), m.motors, m.by_wheel, m.l}
      end

    result =
      Orbital.Attitude.Native.slew_search(
        Arc.path(arc),
        target,
        {u != c.reference, travel},
        arc.dt + slack,
        Arc.rules(cones),
        caps,
        model
      )

    if result == :arithmetic_error, do: raise(ArithmeticError)
    {tried, fastest, margin, blocker, fits, best} = result

    winner =
      if best do
        {rows, dt, clearance, ms} = best
        start = if front, do: arc.t, else: arc.stop - dt

        {legs, _} =
          Enum.map_reduce(rows, start, fn {q, k, n, {ta, tc, peak, acc}, e}, t ->
            stop = t + ta + tc + ta
            {rate, acc, evidence} = binding(e, limits, acc)

            leg = %{
              q: q,
              k: k,
              angle: n,
              ta: ta,
              tc: tc,
              peak: if(peak == rate, do: rate, else: peak),
              acc: acc,
              evidence: evidence,
              t: t,
              stop: stop,
              origin: arc.origin,
              dt: 2 * ta + tc
            }

            {leg, stop}
          end)

        %{legs: legs, dt: dt, margin: clearance, ms: Arc.margins(cones, ms)}
      end

    state = %{
      tried: tried,
      fastest: fastest,
      margin: margin,
      blocker: if(blocker, do: Enum.at(cones, blocker).id),
      fits: fits,
      best: winner
    }

    evidence(state, m)
  end

  defp binding(nil, limits, _), do: {limits.max_rate_deg_s, limits.max_accel_deg_s2, :null}

  defp binding({axis, {rate, _, _, _, _} = result}, _, acc),
    do: {rate, acc, {:stored, axis, result}}

  defp binding({axis, v, a, i, j}, limits, _) do
    caps = limits.agility.caps
    rate = if i == 0, do: limits.max_rate_deg_s, else: v
    accel = if j == 0, do: limits.max_accel_deg_s2, else: a
    vb = if i == 0, do: "declared_rate_cap", else: elem(Enum.at(caps, i - 1), 3)
    ab = if j == 0, do: "declared_accel_cap", else: elem(Enum.at(caps, j - 1), 4)
    {rate, accel, {axis, {rate, accel, vb, ab}}}
  end

  defp visit_routes(arc, obstruction, target, slack, front, limits) do
    {singles, pairs} = candidates(arc, obstruction)
    # Reject candidates against the obstructing rule first. In particular,
    # avoid repeated ephemeris queries on routes that still cut the limb.
    {constraint, _, _, _, _} = obstruction
    cones = [constraint | List.delete(limits.keep_out.cones, constraint)]
    cones = instrument(cones, limits.keep_out.instrument)
    initial = %{best: nil, tried: 0, fastest: nil, margin: nil, blocker: nil, fits: false}

    routes = for vias <- singles ++ pairs, do: [arc.q | vias] ++ [target]

    visit = fn legs, state ->
      try_route(%{state | tried: state.tried + 1}, legs, arc, slack, front, limits, cones)
    end

    cond do
      !limits[:agility] ->
        Enum.reduce(routes, initial, fn qs, state ->
          visit.(fn -> legs(qs, limits) end, state)
        end)

      Envelope.directional?(limits.agility) ->
        routes |> batch(limits, initial, visit) |> evidence(limits.agility)

      true ->
        routes |> stored_batch(limits, initial, visit) |> evidence(limits.agility)
    end
  end

  # Resolve failures only inside the original route visit. An earlier wheel
  # refusal skips the rest of that route, even if a later solve overflowed.
  @doc false
  def stored_batch(routes, limits, initial, visit) do
    paths =
      for route <- routes do
        for [q, to] <- Enum.chunk_every(route, 2, 1, :discard), do: prepare(q, to, limits)
      end

    items = for path <- paths, {_, _, _, item} <- path, is_tuple(item), do: item
    results = Envelope.evaluate(limits.agility, items)

    {state, []} =
      Enum.reduce(paths, {initial, results}, fn path, {state, remaining} ->
        {rows, rest} =
          Enum.map_reduce(path, remaining, fn
            {q, r, n, {:slew, _, axis, _, _, _}}, [result | rest] ->
              {{q, r, n, axis, result}, rest}

            other, rest ->
              {other, rest}
          end)

        {visit.(fn -> Enum.map(rows, &stored_leg(&1, limits)) end, state), rest}
      end)

    state
  end

  defp prepare(q, to, limits) do
    r = Q.delta(q, to)
    n = V.norm(r)

    item =
      if n > 0 do
        inverse = Q.inverse(q)
        axis = Q.rotate(inverse, V.scale(r, 1 / n))

        Envelope.request(
          :slew,
          Q.rotate(inverse, limits.agility.l),
          axis,
          n,
          limits.max_rate_deg_s,
          limits.max_accel_deg_s2
        )
      end

    {q, r, n, item}
  rescue
    ArithmeticError -> :arithmetic_error
  end

  defp stored_leg(:arithmetic_error, _), do: raise(ArithmeticError)

  defp stored_leg({q, r, n, nil}, limits),
    do: leg(q, r, n, limits.max_rate_deg_s, limits.max_accel_deg_s2, :null)

  defp stored_leg({q, r, n, axis, result}, _) do
    {rate, acc, _, _, _} = Envelope.resolve(result)
    leg(q, r, n, rate, acc, {:stored, axis, result})
  end

  # Only the winning route contributes wheel margins to the plan.
  defp evidence(%{best: nil} = state, _), do: state

  defp evidence(state, model) do
    update_in(state.best.legs, fn legs ->
      Enum.map(legs, fn
        %{evidence: :null} = leg ->
          leg

        %{evidence: {:stored, axis, result}} = leg ->
          {_, _, e} = Envelope.stored_phase(model, axis, result)
          %{leg | evidence: e}

        %{evidence: {axis, result}} = leg ->
          {_, _, e} =
            if Map.has_key?(model, :l) do
              Envelope.directional_phase(model, axis, leg.angle, :slew, result)
            else
              Motion.directional_evidence(axis, result)
            end

          %{leg | evidence: e}
      end)
    end)
  end

  defp batch(routes, limits, initial, visit) do
    paths = Enum.map(routes, &directions/1)
    axes = for path <- paths, {_, _, _, axis} <- path, axis != nil, do: axis
    v = limits.max_rate_deg_s
    a = limits.max_accel_deg_s2
    results = Agility.limits_for_axes(limits.agility, axes, v, a)

    {state, []} =
      Enum.reduce(paths, {initial, results}, fn path, {state, remaining} ->
        {legs, rest} =
          Enum.map_reduce(path, remaining, fn
            {q, r, n, nil}, rest ->
              {leg(q, r, n, v, a, :null), rest}

            {q, r, n, axis}, [{rate, acc, _, _} = result | rest] ->
              {leg(q, r, n, rate, acc, {axis, result}), rest}
          end)

        {visit.(fn -> legs end, state), rest}
      end)

    state
  end

  defp directions([_]), do: []

  defp directions([q, to | rest]) do
    r = Q.delta(q, to)
    n = V.norm(r)
    axis = if n > 0, do: Q.rotate(Q.inverse(q), V.scale(r, 1 / n))
    [{q, r, n, axis} | directions([to | rest])]
  end

  defp instrument(cones, nil), do: cones

  defp instrument(cones, measure) do
    Enum.map(cones, fn
      %{reference: ref} = c when is_function(ref) ->
        %{c | reference: fn interval -> measure.(:search_reference, fn -> ref.(interval) end) end}

      c ->
        c
    end)
  end

  defp try_route(state, build_legs, arc, slack, front, limits, cones) do
    legs = build_legs.()
    dt = Enum.sum_by(legs, & &1.dt)
    state = %{state | fastest: min(state.fastest, dt)}

    cond do
      dt > arc.dt + slack ->
        state

      state.best != nil and dt > state.best.dt ->
        state

      true ->
        start = if front, do: arc.t, else: arc.stop - dt

        {legs, _} =
          Enum.map_reduce(legs, start, fn l, t ->
            stop = t + l.ta + l.tc + l.ta
            {%{l | origin: arc.origin, t: t, stop: stop}, stop}
          end)

        state = %{state | fits: true}

        case Arc.check(legs, cones, true) do
          {:ok, ms} ->
            m = Enum.min(Map.values(ms))

            if (state.best == nil or {dt, -m} < {state.best.dt, -state.best.margin}) and
                 torque_ok?(legs, limits) do
              %{state | best: %{legs: legs, dt: dt, margin: m, ms: ms}, margin: m}
            else
              state
            end

          {:blocked, {rule, _, _, _, m}} ->
            if is_nil(state.margin) or m > state.margin,
              do: %{state | margin: m, blocker: rule.id},
              else: state

          _ ->
            state
        end
    end
  catch
    {:wheel_limit, _} -> state
  end

  # Test a competitive leg sequence before it can displace a feasible
  # route. The selected plan is checked again on its complete clock.
  defp torque_ok?(legs, %{rigid_body: _} = limits) do
    plan = %{"source_epoch_s" => 0, "phases" => commands(legs, %{}, 0.0)}
    match?({:ok, _}, Motion.check_torque(plan, limits))
  end

  defp torque_ok?(_, _), do: true

  def commands(legs, template, t) do
    {rows, _} =
      Enum.map_reduce(Enum.with_index(legs, 1), t, fn {l, i}, t ->
        spec = [
          {"slew_accelerate", l.ta, 0, l.acc, 0},
          {"slew_cruise", l.tc, l.peak, 0, l.peak * l.ta / 2},
          {"slew_decelerate", l.ta, l.peak, -l.acc, l.angle - l.peak * l.ta / 2}
        ]

        Enum.map_reduce(spec, t, fn {kind, dt, w, alpha, theta}, t ->
          {Map.merge(template, %{
             "kind" => kind,
             "slew_leg" => i,
             "starts_after_s" => t,
             "ends_after_s" => t + dt,
             "quaternion_wxyz" => Tuple.to_list(Arc.at(l, theta)),
             "angular_velocity_inertial_deg_s" => Tuple.to_list(V.scale(l.k, w)),
             "angular_acceleration_inertial_deg_s2" => Tuple.to_list(V.scale(l.k, alpha))
           }), t + dt}
        end)
      end)

    List.flatten(rows)
  end

  def legs([_], _), do: []

  def legs([q, to | rest], limits) do
    r = Q.delta(q, to)
    n = V.norm(r)
    {v, a, e} = Motion.leg_limits(limits, q, r, n)
    [leg(q, r, n, v, a, e) | legs([to | rest], limits)]
  end

  defp leg(q, r, n, v, a, e) do
    {peak, ta, tc} = Motion.slew_times(n, v, a)
    leg = Arc.arc(q, r, 0, 2 * ta + tc, ta)
    Map.merge(leg, %{peak: peak, tc: tc, acc: a, evidence: e})
  end

  defp candidates(a, {cone, u, radius, p, _}) do
    q = Arc.at(a, p)
    b = Q.rotate(q, cone.axis)
    tangent = unit(V.cross(a.k, b), perpendicular(u))
    radial = V.subtract(b, V.scale(u, V.dot(u, b)))
    lateral = unit(radial, unit(V.cross(u, tangent), perpendicular(u)))
    along = unit(V.cross(lateral, u), tangent)
    along = if V.dot(along, tangent) < 0, do: V.scale(along, -1), else: along

    singles =
      for pad <- [0.25, 1.5, 5, 12, 25, 45, 70, 100], sign <- [1, -1] do
        [via(q, cone.axis, u, V.scale(lateral, sign), radius + pad)]
      end

    pairs =
      for span <- [30, 55, 75], pad <- [1, 5, 15, 35], sign <- [1, -1] do
        for side <- [-1, 1] do
          heading =
            V.add(
              V.scale(lateral, sign * :math.cos(span * @rad)),
              V.scale(along, side * :math.sin(span * @rad))
            )

          base = Arc.at(a, p + side * min(radius, if(side < 0, do: p, else: a.angle - p)) * 0.65)
          via(base, cone.axis, u, heading, radius + pad)
        end
      end

    {Enum.take(singles, @single_cap), Enum.take(pairs, @pair_cap)}
  end

  defp via(q, axis, u, heading, radius) do
    theta = min(179.99, radius) * @rad
    goal = V.add(V.scale(u, :math.cos(theta)), V.scale(heading, :math.sin(theta)))
    b = Q.rotate(q, axis)
    normal = V.cross(b, goal)
    angle = :math.atan2(V.norm(normal), V.dot(b, goal)) / @rad
    Q.multiply(Q.increment(V.scale(unit(normal, perpendicular(b)), angle)), q)
  end

  defp perpendicular({x, _, _} = v) do
    unit(V.cross(v, if(abs(x) < 0.8, do: {1, 0, 0}, else: {0, 1, 0})), {0, 0, 1})
  end

  defp unit(v, other) do
    n = V.norm(v)
    if n < 1.0e-10, do: other, else: V.scale(v, 1 / n)
  end
end
