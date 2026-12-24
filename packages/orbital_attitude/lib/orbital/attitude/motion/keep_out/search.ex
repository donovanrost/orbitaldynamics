defmodule Orbital.Attitude.Motion.KeepOut.Search do
  @moduledoc false
  alias Orbital.Attitude.Motion
  alias Motion.KeepOut.Arc
  alias Orbital.Foundation.Quaternion, as: Q
  alias Orbital.Foundation.Vector3, as: V
  @rad :math.pi() / 180
  @single_cap 16
  @pair_cap 24

  def run(arc, obstruction, target, slack, front, limits) do
    {singles, pairs} = candidates(arc, obstruction)
    initial = %{best: nil, tried: 0, fastest: nil, margin: nil, fits: false}

    Enum.reduce(singles ++ pairs, initial, fn vias, state ->
      try_route(
        %{state | tried: state.tried + 1},
        [arc.q | vias] ++ [target],
        arc,
        slack,
        front,
        limits
      )
    end)
  end

  defp try_route(state, qs, arc, slack, front, limits) do
    legs = legs(qs, limits)
    dt = Enum.sum_by(legs, & &1.dt)
    state = %{state | fastest: min(state.fastest, dt)}

    cond do
      dt > arc.dt + slack ->
        state

      state.best != nil and dt > state.best.dt ->
        state

      true ->
        start = if front, do: arc.t, else: arc.t + arc.dt - dt
        {legs, _} = Enum.map_reduce(legs, start, fn l, t -> {%{l | t: t}, t + l.dt} end)
        state = %{state | fits: true}

        case Arc.check(legs, limits.keep_out.cones, true) do
          {:ok, ms} ->
            m = Enum.min(Map.values(ms))

            if state.best == nil or {dt, -m} < {state.best.dt, -state.best.margin} do
              %{state | best: %{legs: legs, dt: dt, margin: m, ms: ms}, margin: m}
            else
              state
            end

          {:blocked, {_, _, _, _, m}} ->
            %{state | margin: max(state.margin || -360.0, m)}

          _ ->
            state
        end
    end
  catch
    {:wheel_limit, _} -> state
  end

  def legs([_], _), do: []

  def legs([q, to | rest], limits) do
    r = Q.delta(q, to)
    n = V.norm(r)
    {v, a, e} = Motion.leg_limits(limits, q, r, n)
    {peak, ta, tc} = Motion.slew_times(n, v, a)
    leg = Arc.arc(q, r, 0, 2 * ta + tc, ta)
    [Map.merge(leg, %{peak: peak, tc: tc, acc: a, evidence: e}) | legs([to | rest], limits)]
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
