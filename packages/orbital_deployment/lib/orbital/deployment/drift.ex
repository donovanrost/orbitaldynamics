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

        {a, out, pieces}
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
    %{a: s.a, t: s.t + back.dt, u: s.u + back.u, w: s.w + back.w}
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

  def matrix(c, arcs, deadline) do
    Enum.zip_with(c.craft, arcs, fn v, row ->
      for slot <- c.slots do
        Enum.reduce(row, nil, fn {a, out, pieces}, best ->
          Enum.reduce_while(pieces, best, fn {l, r}, best ->
            if l.t > deadline + 1.0e-6 or l.a < c.floor do
              {:halt, best}
            else
              phase = slot["nodal_phase_deg"]
              lo = ceil((min(l.u, r.u) - phase - 1.0e-9) / 360)
              hi = floor((max(l.u, r.u) - phase + 1.0e-9) / 360)

              chosen =
                Enum.reduce(lo..hi//1, best, fn wrap, best ->
                  target = phase + 360 * wrap

                  f =
                    if abs(r.u - l.u) < 1.0e-12,
                      do: 0.0,
                      else: max(0.0, min(1.0, (target - l.u) / (r.u - l.u)))

                  w = l.w + f * (r.w - l.w)
                  t = l.t + f * (r.t - l.t)
                  radius = l.a + f * (r.a - l.a)

                  if abs(Orbit.wrap(w - slot["raan_deg"])) <= c.node_tol and
                       t <= deadline + 1.0e-6 and radius >= c.floor do
                    back = transfer(c.m, radius, c.m.a)
                    dv = out.cost + back.cost
                    key = if c.objective == "time", do: {t, dv}, else: {dv, t}

                    if dv <= v.cap + 1.0e-9 and (best == nil or key < best.key) and
                         t + 1.0e-6 >= out.dt + back.dt do
                      burns = commands(out, 0) ++ commands(back, max(out.dt, t - back.dt))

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
                end)

              {:cont, chosen}
            end
          end)
        end)
      end
    end)
  end

  defp commands(leg, _) when leg.dt == 0, do: []
  defp commands(leg, t), do: [{t, leg.d1}, {t + leg.dt, leg.d2}]

  def solve(rows, c) do
    costs = for row <- rows, do: for(plan <- row, do: plan && elem(plan.key, 0))

    if cols = Assignment.solve(costs, if(c.objective == "time", do: :max, else: :sum)) do
      Enum.zip_with(rows, cols, &Enum.at/2)
    end
  end
end
