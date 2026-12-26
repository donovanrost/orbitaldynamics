defmodule Orbital.MissionAnalysis.Resource.Battery.Bus do
  @moduledoc false
  alias Orbital.MissionAnalysis.Resource.Battery.Circuit
  alias Orbital.MissionAnalysis.Resource.Generation.SolarArray.Electrical.Curve
  alias Orbital.MissionAnalysis.Path.Result

  def initial(c) do
    Map.merge(Circuit.initial(c), %{
      "shed_wh" => 0.0,
      "shed_by_group_wh" => Map.new(Map.get(c, "shed_order", []), &{&1, 0.0}),
      "bus" => %{"segment" => :null, "latched" => 0, "min_v" => :null, "max_v" => :null}
    })
  end

  def loads(c, params, load) do
    order = Map.get(c, "shed_order", [])
    groups = Map.get(params, "sheddable_w", %{})

    unless Circuit.direct?(c) and is_map(groups) and
             Enum.all?(groups, fn {id, w} -> id in order and is_number(w) and w >= 0 end) and
             is_number(load) and Enum.sum(Map.values(groups)) <= load,
           do:
             raise(
               ArgumentError,
               "sheddable_w must be a declared subset of battery bus mode power"
             )

    Enum.map(order, &(Map.get(groups, &1, 0) * 1.0))
  end

  def prepare(cell, temp, strings, load, groups) do
    {m, _} = Circuit.operating_point(cell, temp, 0.0)
    edges = strings |> Enum.flat_map(&Curve.switches/1) |> Enum.uniq() |> Enum.sort(:desc)
    Map.merge(m, %{strings: strings, edges: edges, load: load, groups: groups})
  end

  # Positive i discharges a single cell. Each smooth branch has strictly
  # concave available power. Traverse in descending pack voltage, splitting
  # at zero current as well as at the bypass and blocking transitions.
  def point(m, z, v, latch) do
    {u, rc, e, j} = Circuit.properties(m, z)
    {_, rd, _, _} = Circuit.properties(%{m | rs: m.discharge}, z)
    x = u - v
    if x <= 0, do: throw(:domain)
    cv = (m.max_v - x) / rc
    a = if z >= 1 or m.blocked, do: 0.0, else: -m.charge_a

    b =
      if z <= 0 or m.temp < elem(m.dw, 0) or m.temp > elem(m.dw, 1), do: 0.0, else: m.discharge_a

    lo = max(a, if(x > m.max_v, do: (x - m.max_v) / rd, else: -cv))
    hi = min(b, (x - m.min_v) / if(x < m.min_v, do: rc, else: rd))
    if lo > hi, do: throw(:domain)

    mode =
      cond do
        lo > 0 -> :overvoltage
        lo == 0 -> :blocked
        cv < m.charge_a -> :cv
        true -> :cc
      end

    watts = Enum.reduce(Enum.take(m.groups, latch), m.load, &(&2 - &1))
    solve(m, x, rc, rd, lo, hi, mode, watts, latch) |> Map.merge(%{j: j, e: e})
  end

  defp solve(m, x, rc, rd, lo, hi, mode, watts, latch) do
    start = sample(m, x, if(lo > 0, do: rd, else: rc), lo, watts)

    cond do
      mode == :overvoltage and start.h > 0 ->
        throw(:domain)

      start.h >= 0 ->
        Map.merge(start, %{mode: if(mode == :overvoltage, do: :coupled, else: mode), latch: latch})

      true ->
        best = if lo < 0, do: scan(m, x, rc, lo, min(hi, 0.0), watts, start), else: start

        best =
          if best.h < 0 and hi > 0, do: scan(m, x, rd, max(lo, 0.0), hi, watts, best), else: best

        cond do
          best.h >= 0 ->
            Map.merge(best, %{mode: :coupled, latch: latch})

          latch < length(m.groups) ->
            solve(m, x, rc, rd, lo, hi, mode, watts - Enum.at(m.groups, latch), latch + 1)

          best.h + watts < 0 ->
            # The field cannot even sustain the minimum allowed terminal
            # voltage with every load disconnected.
            throw(:domain)

          true ->
            Map.merge(best, %{mode: :shortfall, latch: latch})
        end
    end
  end

  defp sample(m, x, r, i, watts) do
    v = m.ns * (x - r * i)
    {a, d, q} = Curve.parallel(m.strings, v)
    dv = -m.ns * r

    %{
      i: i,
      v: v,
      r: r,
      solar: v * a,
      h: v * (a + m.np * i) - watts,
      d: dv * (a + m.np * i) + v * (dv * d + m.np),
      q: dv * dv * (2 * d + v * q) + 2 * m.np * dv
    }
  end

  # No conducting branch anywhere in the voltage window. Use the
  # cancellation-free quadratic, including the bare-battery power maximum.
  defp scan(%{edges: edges} = m, x, r, lo, hi, watts, best) when edges == [] or hd(edges) <= 0 do
    peak = sample(m, x, r, min(hi, max(lo, x / (2 * r))), watts)

    cond do
      peak.h < 0 ->
        if peak.h > best.h, do: peak, else: best

      peak.h == 0 ->
        peak

      true ->
        p = watts / m.scale
        i = 2 * p / (x + :math.sqrt(max(0.0, x * x - 4 * r * p)))
        %{sample(m, x, r, i, watts) | h: 0.0}
    end
  end

  defp scan(m, x, r, lo, hi, watts, best) do
    cuts = for v <- m.edges, i = (x - v / m.ns) / r, lo < i and i < hi, do: i
    f = &sample(m, x, r, &1, watts)

    Enum.reduce_while(cuts ++ [hi], {lo, best}, fn b, {a, best} ->
      right = f.(b)
      pad = (b - a) * 1.0e-12

      peak =
        cond do
          right.h >= 0 or f.(b - pad).d >= 0 ->
            right

          f.(a + pad).d <= 0 ->
            f.(a)

          true ->
            f.(
              Curve.root(a, b, (a + b) * 0.5, fn i ->
                p = f.(i)
                {p.d, p.q}
              end)
            )
        end

      if peak.h >= 0 do
        i =
          if peak.h == 0 and peak.d >= 0 do
            peak.i
          else
            Curve.root(a, peak.i, a, fn i ->
              p = f.(i)
              {-p.h, -p.d}
            end)
          end

        {:halt, {b, %{f.(i) | h: 0.0}}}
      else
        {:cont, {b, if(peak.h > best.h, do: peak, else: best)}}
      end
    end)
    |> elem(1)
  end

  def checks(reserve, miss, shed),
    do: [
      Circuit.check("battery_reserve", reserve, "1"),
      Circuit.check("battery_energy_supply", -miss, "Wh"),
      Circuit.check("battery_bus_load_shed", -shed, "Wh")
    ]

  def issue(segment, a, b, checks, groups) do
    %{
      "starts_at_s" => a,
      "ends_at_s" => b,
      "evaluated_at_s" => a + (b - a) / 2,
      "scope" => segment.scope,
      "phase" => segment.phase,
      "mode" => segment.mode,
      "checks" => checks,
      "metrics" =>
        Orbital.MissionAnalysis.ReportData.pending(
          %{"shed_by_group_wh" => groups},
          "resource metrics"
        )
    }
  end

  def step(state, session, input, dt, channels, metrics, load, phase) do
    c = session.configuration
    order = Map.get(c, "shed_order", [])
    groups = loads(c, input.mode["parameters"], Map.get(input, :base_load_w, load))
    strings = Enum.flat_map(channels, &elem(&1, 1))
    temp = Map.get(input, :battery_temperature_k, session.circuit.temperature)
    m = prepare(session.circuit, temp, strings, load + phase, groups)
    seg = Map.get(input, :segment_start_s, 0.0)
    bus = state["bus"]
    latch = if bus["segment"] == seg, do: bus["latched"], else: 0
    z = state["soc"]
    v = state["polarization_v"]
    start = point(m, z, v, latch)

    s = %{
      z: z,
      v: v,
      low: z,
      a: start,
      t: 0.0,
      count: 0,
      heat: 0.0,
      ah: 0.0,
      miss: 0.0,
      spill: 0.0,
      solar: 0.0,
      shed: Enum.map(groups, fn _ -> 0.0 end),
      min_v: start.v,
      max_v: start.v
    }

    s = advance(m, s, dt)
    by_id = Map.new(Enum.zip(order, s.shed))
    shed = Enum.reduce(s.shed, 0.0, &+/2)

    bus = %{
      "segment" => seg,
      "latched" => s.a.latch,
      "min_v" => min(bus["min_v"], s.min_v),
      "max_v" => if(bus["max_v"] == :null, do: s.max_v, else: max(bus["max_v"], s.max_v))
    }

    next = %{
      state
      | "soc" => s.z,
        "polarization_v" => s.v,
        "throughput_ah" => state["throughput_ah"] + s.ah,
        "heat_j" => state["heat_j"] + s.heat,
        "unserved_wh" => state["unserved_wh"] + s.miss,
        "curtailed_wh" => state["curtailed_wh"] + s.spill,
        "shed_wh" => state["shed_wh"] + shed,
        "shed_by_group_wh" =>
          Map.merge(state["shed_by_group_wh"], by_id, fn _, a, b -> a + b end),
        "bus" => bus
    }

    {arrays, metrics} = Map.pop(metrics, "arrays")
    next = if arrays, do: Map.put(next, "arrays", arrays), else: next

    rows =
      for {ch, branches} <- channels do
        %{"id" => ch.id, "current_a" => Curve.current(branches, s.a.v), "voltage_v" => s.a.v}
      end

    checks = checks(s.low - m.reserve, s.miss, shed)

    evidence = %{
      "load_w" => load + phase,
      "generation_w" => s.solar / dt,
      "generation_evidence" => Map.put(metrics, "channels", rows),
      "cell_temperature_k" => temp,
      "heat_j" => s.heat,
      "substeps" => s.count,
      "bus_start_v" => start.v,
      "terminal_v" => s.a.v,
      "current_a" => s.a.i * m.np,
      "bus_mode" => Atom.to_string(s.a.mode),
      "shunted_w" => s.spill * 3600 / dt,
      "shed_wh" => shed,
      "shed_by_group_wh" => by_id,
      "shed_groups" => Enum.filter(Enum.take(order, s.a.latch), &(by_id[&1] > 0))
    }

    {:ok, next, Result.build(checks, evidence)}
  rescue
    ArithmeticError -> Circuit.unknown(state)
  catch
    :domain -> Circuit.unknown(state)
  end

  defp advance(_, s, dt) when s.t >= dt, do: s
  defp advance(_, s, _) when s.count >= 4096, do: throw(:domain)

  defp advance(m, s, dt) do
    h = dt - s.t
    advance(m, piece(m, s, h, 0.0, nil, min(1.0e-5, max(1.0e-10, h * 1.0e-9))), dt)
  end

  defp regime(p), do: {p.mode, p.latch, p.j, p.i > 0}
  defp clamp(z), do: max(0.0, min(1.0, z))

  defp piece(m, s, h, lo, hi, tol) do
    a = s.a
    if s.t + h <= s.t, do: throw(:domain)
    {_, mean, _} = Circuit.relax(m, s.v, a.i, h)
    b = point(m, clamp(s.z - a.i * h / (2 * m.q)), mean, a.latch)

    {i, v, loss} =
      if a.mode == :cv do
        {predicted, _, _} = Circuit.taper(m, s.v, a.i, a.r, a.j, h)
        {_, r, _, _} = Circuit.properties(m, clamp(s.z - predicted * h / (2 * m.q)))
        Circuit.taper(m, s.v, if(r == a.r, do: a.i, else: a.i * a.r / r), r, a.j, h)
      else
        {w, _, heat} = Circuit.relax(m, s.v, b.i, h)
        {b.i, w, b.i * b.i * b.r * h + heat}
      end

    raw = s.z - i * h / m.q
    z = clamp(raw)
    last = point(m, z, v, max(a.latch, b.latch))
    event = regime(a) != regime(b) or regime(a) != regime(last) or z != raw

    cond do
      event and h - lo > tol ->
        piece(m, s, (lo + h) * 0.5, lo, h, tol)

      not event and hi != nil ->
        piece(m, s, if(hi - h <= tol, do: hi, else: (hi + h) * 0.5), h, hi, tol)

      true ->
        spill =
          case a.mode do
            :cv -> max(0.0, a.h + a.v * m.np * (i - a.i))
            :coupled -> 0.0
            _ -> max(0.0, b.h)
          end

        shed =
          Enum.zip_with([s.shed, m.groups, Enum.to_list(1..length(m.groups)//1)], fn [wh, w, k] ->
            if k <= a.latch, do: wh + w * h / 3600, else: wh
          end)

        %{
          s
          | z: z,
            v: v,
            a: last,
            t: s.t + h,
            count: s.count + 1,
            low: min(s.low, z),
            min_v: min(s.min_v, last.v),
            max_v: max(s.max_v, last.v),
            heat: s.heat + (loss - i * m.temp * b.e * h) * m.scale,
            ah: s.ah + abs(i) * m.np * h / 3600,
            spill: s.spill + spill * h / 3600,
            miss: s.miss + max(0.0, -b.h) * h / 3600,
            solar: s.solar + if(a.mode == :cv, do: a.solar, else: b.solar) * h,
            shed: shed
        }
    end
  end
end
