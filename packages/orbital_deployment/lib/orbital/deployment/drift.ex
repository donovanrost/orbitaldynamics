defmodule Orbital.Deployment.Drift do
  @moduledoc false
  alias Orbital.Deployment.{Orbit, Weather, Assignment}
  @step 10800

  # Integrate once per vehicle and drift altitude. Phases and nodes are
  # unwrapped residuals in the moving target frame.
  def prepare(c) do
    limit = List.last(c.times)

    for v <- c.craft do
      for a <- c.grid, a >= c.floor and v.a >= c.floor and c.m.a >= c.floor do
        out = transfer(c.m, v.a, a)
        coast_mass = v.mass * remaining(out.cost, v.isp)
        b = v.low.b * v.mass / coast_mass
        seed = %{a: a, t: out.dt, u: v.u + out.u, w: v.w + out.w}
        first = arrival(c.m, seed)
        stop = max(limit - out.dt, 0.0)
        count = if c.drag, do: max(1, ceil(stop / @step)), else: 1

        {pieces, _} =
          Enum.map_reduce(1..count, {seed, first}, fn _, {state, prev} ->
            next = advance(c, state, b, stop / count)
            last = arrival(c.m, next)
            {{prev, last}, {next, last}}
          end)

        {a, out, monotone(pieces)}
      end
    end
  end

  defp advance(c, s, b, dt) do
    t = s.t + dt / 2
    da = b * Weather.loss(c.table, max(c.floor, s.a), t) * dt
    loss = b * Weather.loss(c.table, max(c.floor, s.a - da / 2), t) * dt
    r = max(c.floor, s.a - loss / 2)
    {u, w} = Orbit.rates(c.m, r)

    %{
      a: max(c.floor - 1, s.a - loss),
      t: s.t + dt,
      u: s.u + (u - c.m.u) * dt,
      w: s.w + (w - c.m.w) * dt
    }
  end

  defp arrival(m, s) do
    back = transfer(m, s.a, m.a)
    %{a: s.a, t: s.t, u: s.u + back.u, w: s.w + back.w}
  end

  defp transfer(_m, r, s) when abs(r - s) < 1.0e-9,
    do: %{dt: 0.0, cost: 0.0, u: 0.0, w: 0.0, d1: 0.0, d2: 0.0}

  defp transfer(m, r, s) do
    a = (r + s) / 2
    mu = Orbit.mu()
    d1 = 1000 * (:math.sqrt(mu * (2 / r - 1 / a)) - :math.sqrt(mu / r))
    d2 = 1000 * (:math.sqrt(mu / s) - :math.sqrt(mu * (2 / s - 1 / a)))
    {u, w} = Orbit.rates(m, a)
    dt = 180 / u
    %{dt: dt, cost: abs(d1) + abs(d2), u: (u - m.u) * dt, w: (w - m.w) * dt, d1: d1, d2: d2}
  end

  defp remaining(dv, isp), do: :math.exp(-dv / (isp * Orbital.Propulsion.g0()))

  # A decaying raised orbit can cross the target altitude and reverse
  # drift. Index each monotone run separately so a slot can have two roots.
  defp monotone(pieces) do
    pieces
    |> Enum.chunk_by(fn {a, b} -> a.u <= b.u end)
    |> Enum.map(fn run ->
      {left, _} = hd(run)
      {_, right} = List.last(run)
      {left, right, List.to_tuple(run)}
    end)
  end

  defp bracket(run, _, lo, hi, _) when hi - lo == 1, do: elem(run, lo)

  defp bracket(run, x, lo, hi, rising) do
    k = div(lo + hi, 2)
    {point, _} = elem(run, k)

    before = point.u <= x

    if before == rising,
      do: bracket(run, x, k, hi, rising),
      else: bracket(run, x, lo, k, rising)
  end

  def matrix(c, arcs, deadline) do
    Enum.zip_with(c.craft, arcs, fn v, row ->
      for slot <- c.slots do
        Enum.reduce(row, nil, fn {a, out, runs}, best ->
          Enum.reduce(runs, best, fn {left, right, run}, best ->
            phase = slot["nodal_phase_deg"]
            lo = ceil((min(left.u, right.u) - phase - 1.0e-9) / 360)
            hi = floor((max(left.u, right.u) - phase + 1.0e-9) / 360)

            Enum.reduce(lo..hi//1, best, fn wrap, best ->
              target = phase + 360 * wrap
              {l, r} = bracket(run, target, 0, tuple_size(run), left.u <= right.u)
              candidate(c, v, slot, deadline, a, out, l, r, target, best)
            end)
          end)
        end)
      end
    end)
  end

  defp candidate(c, v, slot, deadline, a, out, l, r, target, best) do
    f =
      if abs(r.u - l.u) < 1.0e-12, do: 0.0, else: max(0.0, min(1.0, (target - l.u) / (r.u - l.u)))

    w = l.w + f * (r.w - l.w)
    coast_end = l.t + f * (r.t - l.t)
    radius = l.a + f * (r.a - l.a)

    back = transfer(c.m, radius, c.m.a)
    t = coast_end + back.dt

    if abs(Orbit.wrap(w - slot["raan_deg"])) <= c.node_tol and t <= deadline + 1.0e-6 and
         radius >= c.floor do
      dv = out.cost + back.cost
      key = if c.objective == "time", do: {t, dv}, else: {dv, t}

      if dv <= v.cap and (best == nil or key < best.key) and t + 1.0e-6 >= out.dt + back.dt do
        burns = commands(out, 0) ++ commands(back, coast_end)

        %{
          slot: slot,
          t: t,
          dv: dv,
          fuel: v.mass * (1 - remaining(dv, v.isp)),
          burns: burns,
          key: key,
          drift: a,
          a: c.m.a,
          u: target + c.m.u * t,
          w: w + c.m.w * t,
          loss: a - radius,
          drag_phase:
            target - v.u - out.u - back.u -
              (elem(Orbit.rates(c.m, a), 0) - c.m.u) * (t - out.dt - back.dt)
        }
      else
        best
      end
    else
      best
    end
  end

  defp commands(leg, _) when leg.dt == 0, do: []
  defp commands(leg, t), do: [{t, leg.d1}, {t + leg.dt, leg.d2}]

  def plan(c, arcs, deadline) do
    rows = matrix(c, arcs, deadline)

    if c.objective == "time" do
      if fastest = solve(rows, c) do
        limit = Enum.max_by(fastest, & &1.t).t
        # A slower option on a noncritical vehicle can save propellant.
        plan(%{c | objective: "delta_v"}, arcs, limit)
      end
    else
      solve(rows, c)
    end
  end

  def solve(rows, c) do
    costs = for row <- rows, do: for(plan <- row, do: plan && elem(plan.key, 0))

    if cols = Assignment.solve(costs, if(c.objective == "time", do: :max, else: :sum)) do
      Enum.zip_with(rows, cols, &Enum.at/2)
    end
  end
end
