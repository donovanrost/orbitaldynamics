defmodule Orbital.Deployment.Windows do
  @moduledoc false
  alias Orbital.Deployment.{Orbit, Weather, Assignment}
  @step 10800

  # Integrate along a common decaying reference. Each knot stores elapsed
  # time, cumulative loss per unit B and its first moment about arrival.
  def prepare(c, start, stop, scale, fixed \\ false) do
    t = stop - start
    a = average(c.craft, & &1.a)
    b = average(c.craft, &(&1.low.b + c.fraction * (&1.high.b - &1.low.b)))
    n = ceil(t / @step)
    dt = t / n

    {points, {q, j}} =
      Enum.map_reduce(1..n, {0.0, 0.0}, fn k, {q, j} ->
        mid = (k - 0.5) * dt
        radius = max(c.floor, a - b * q)
        loss = Weather.loss(c.table, radius, start + mid) * scale * dt
        dq = Weather.loss(c.table, max(c.floor, radius - b * loss / 2), start + mid) * scale * dt
        next = {q + dq, j + dq * (t - mid)}
        {{q, j, (k - 1) * dt, dq / dt}, next}
      end)

    final = a - b * q

    if final >= c.floor and Enum.all?(c.craft, &(&1.a >= c.floor)) and q > 0 do
      # Linearize angular rates at the mean reference altitude.
      r = a - b * j / t
      {u, w} = Orbit.rates(c.m, r)
      {u1, w1} = Orbit.rates(c.m, r + 0.001)
      du = (u1 - u) * 1000
      dw = (w1 - w) * 1000

      profile = %{
        knots: List.to_tuple(points),
        q: q,
        j: j,
        t: t,
        dt: dt,
        start: start,
        final: final,
        du: du,
        dw: dw
      }

      bounds =
        for v <- c.craft do
          delta = v.high.b - v.low.b
          width = (v.a - final - v.low.b * q) / delta

          if width >= -1.0e-9 and width <= q + 1.0e-9 do
            width = max(0.0, min(q, width))
            base = v.u + u * t + du * ((v.a - r) * t - v.low.b * j)
            node = v.w + w * t + dw * ((v.a - r) * t - v.low.b * j)
            lo = base - du * delta * (j - moment(profile, q - width))
            hi = base - du * delta * moment(profile, width)
            %{width: width, base: base, node: node, delta: delta, lo: lo, hi: hi}
          end
        end

      if Enum.all?(bounds) do
        offset =
          cond do
            fixed ->
              recenter(bounds, c.slots)

            c.offset != nil ->
              c.offset + u * t

            true ->
              circular_midpoint(bounds) -
                center(Enum.map(c.slots, & &1["nodal_phase_deg"]))
          end

        rows =
          for edge <- bounds do
            for slot <- c.slots do
              phase = slot["nodal_phase_deg"] + offset
              mid = (edge.lo + edge.hi) / 2
              target = mid + Orbit.wrap(phase - mid)
              if target >= edge.lo - 1.0e-8 and target <= edge.hi + 1.0e-8, do: target
            end
          end

        {profile, bounds, rows}
      end
    end
  end

  defp circular_midpoint([first | _] = bounds) do
    ref = (first.lo + first.hi) / 2
    ref + average(bounds, &Orbit.wrap((&1.lo + &1.hi) / 2 - ref))
  end

  defp recenter(bounds, slots) do
    mids = Enum.zip_with(bounds, slots, fn b, s -> (b.lo + b.hi) / 2 - s["nodal_phase_deg"] end)
    ref = hd(mids)

    ranges =
      Enum.zip_with(mids, bounds, fn x, b ->
        m = ref + Orbit.wrap(x - ref)
        {m - (b.hi - b.lo) / 2, m + (b.hi - b.lo) / 2}
      end)

    (Enum.max(Enum.map(ranges, &elem(&1, 0))) + Enum.min(Enum.map(ranges, &elem(&1, 1)))) / 2
  end

  defp center(xs) do
    sorted = Enum.sort(xs)

    {a, b} =
      Enum.zip(sorted, tl(sorted) ++ [hd(sorted) + 360]) |> Enum.max_by(fn {a, b} -> b - a end)

    (b + a + 360) / 2
  end

  defp average(xs, f), do: Enum.sum_by(xs, f) / length(xs)

  def solve(nil, _, _), do: nil

  def solve({p, bounds, rows}, c, fixed) do
    cols = if fixed, do: Enum.to_list(0..(length(rows) - 1)), else: Assignment.match(rows, 1.0e15)

    if cols do
      plans =
        Enum.zip_with([bounds, rows, cols, c.craft], fn [edge, row, col, v] ->
          if target = Enum.at(row, col) do
            wanted = (edge.base - target) / (p.du * edge.delta)
            x = bisect(p, edge.width, wanted, 0.0, p.q - edge.width, 40)
            {s, _} = at(p, x)
            {e, _} = at(p, x + edge.width)
            window = {s + p.start, e + p.start}

            %{
              slot: Enum.at(c.slots, col),
              t: p.start + p.t,
              dv: 0.0,
              fuel: 0.0,
              window: window,
              a: p.final,
              u: target,
              w: edge.node - p.dw * edge.delta * wanted,
              loss: v.a - p.final,
              profile: p
            }
          end
        end)

      if Enum.all?(plans), do: plans
    end
  end

  defp bisect(_, _, _, lo, hi, 0), do: (lo + hi) / 2

  defp bisect(p, width, wanted, lo, hi, k) do
    x = (lo + hi) / 2

    if moment(p, x + width) - moment(p, x) > wanted,
      do: bisect(p, width, wanted, x, hi, k - 1),
      else: bisect(p, width, wanted, lo, x, k - 1)
  end

  defp moment(p, x), do: elem(at(p, x), 1)

  defp at(p, x) do
    {q, j, t, rate} = find(p.knots, x, 0, tuple_size(p.knots))
    dt = (x - q) / rate
    {min(p.t, max(0.0, t + dt)), j + (x - q) * (p.t - t - dt / 2)}
  end

  defp find(rows, _, lo, hi) when hi - lo == 1, do: elem(rows, lo)

  defp find(rows, x, lo, hi) do
    k = div(lo + hi, 2)
    if elem(elem(rows, k), 0) > x, do: find(rows, x, lo, k), else: find(rows, x, k, hi)
  end

  def predicted_loss(p, v, {s, e}, stop) do
    q = amount(p, stop)
    v.low.b * q + (v.high.b - v.low.b) * (amount(p, min(stop, e)) - amount(p, min(stop, s)))
  end

  defp amount(p, time) do
    t = time - p.start
    {q, _, ts, rate} = elem(p.knots, min(tuple_size(p.knots) - 1, max(0, floor(t / p.dt))))
    q + (t - ts) * rate
  end
end
