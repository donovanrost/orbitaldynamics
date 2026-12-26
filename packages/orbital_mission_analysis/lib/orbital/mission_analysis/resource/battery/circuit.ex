defmodule Orbital.MissionAnalysis.Resource.Battery.Circuit do
  @moduledoc """
  A balanced series/parallel pack. Positive cell current discharges.
  Tables are row-major in temperature, then state of charge.
  """
  alias Orbital.Foundation.Arguments, as: A
  alias Orbital.MissionAnalysis.Support
  alias Orbital.MissionAnalysis.Path.{CheckResult, Result}
  alias Orbital.MissionAnalysis.Resource.Battery.Ageing

  def direct?(%{
        "generation" => %{"electrical" => %{"channels" => [%{"kind" => "battery_bus"} | _]}}
      }),
      do: true

  def direct?(_), do: false

  def prepare(c) do
    direct = direct?(c)

    fields =
      if direct,
        do: Map.keys(Map.take(c, ["shed_order"])),
        else: ~w(charge_converter_efficiency discharge_converter_efficiency)

    order = Map.get(c, "shed_order", [])

    unless is_list(order) and Enum.uniq(order) == order,
      do: raise(ArgumentError, "expected unique shed_order")

    Enum.each(order, &A.id!/1)

    Support.fields!(
      c,
      ~w(storage cell series parallel initial_soc max_depth_of_discharge
      phase_load_w generation) ++
        fields ++
        Map.keys(Map.take(c, ~w(temperature_k usage initial_polarization_v))),
      "circuit battery"
    )

    p = c["cell"]

    Support.fields!(
      p,
      ~w(capacity_ah reference_k soc ocv_v entropy_v_k temperature_k charge_ohm discharge_ohm
      min_v max_v charge_a discharge_a charge_window_k discharge_window_k) ++
        Map.keys(Map.take(p, ~w(rc ageing))),
      "cell"
    )

    {capacity, growth} =
      case {p["ageing"], c["usage"]} do
        {_, nil} -> {1.0, 1.0}
        {params, usage} when is_map(params) -> Ageing.factors(params, usage)
        _ -> raise ArgumentError, "usage requires ageing data"
      end

    z = axis(p["soc"], 0, 1)
    unless hd(z) == 0 and List.last(z) == 1, do: raise(ArgumentError, "SOC table must span [0,1]")
    t = axis(p["temperature_k"], 1, 1000)
    n = length(z)
    m = length(t)
    ref = A.number!(p["reference_k"], "reference K", hd(t), List.last(t))
    u = vector(p["ocv_v"], n, 0.01, 100)
    entropy = vector(p["entropy_v_k"], n, -0.1, 0.1)

    for temp <- [hd(t), List.last(t)] do
      volts = Enum.zip_with(u, entropy, &(&1 + (temp - ref) * &2))

      unless hd(volts) > 0 and Enum.sort(volts) == volts,
        do: raise(ArgumentError, "expected positive nondecreasing OCV")
    end

    {cap, r1} =
      case p["rc"] do
        nil ->
          {0.0, List.duplicate(0.0, m)}

        rc ->
          Support.fields!(rc, ~w(capacitance_f resistance_ohm), "polarization")

          {A.positive!(rc["capacitance_f"], "capacitance"),
           vector(rc["resistance_ohm"], m, 1.0e-9, 1.0e6) |> Enum.map(&(&1 * growth))}
      end

    for k <- ~w(series parallel),
        do:
          unless(is_integer(c[k]) and c[k] in 1..100_000,
            do: raise(ArgumentError, "invalid pack count")
          )

    A.number!(c["initial_soc"], "initial SOC", 0, 1)
    limit = if cap == 0, do: 0, else: 100
    A.number!(Map.get(c, "initial_polarization_v", 0), "polarization", -limit, limit)
    temp = if Map.has_key?(c, "temperature_k"), do: A.positive!(c["temperature_k"], "cell K")
    lo = A.positive!(p["min_v"], "cut-off")
    hi = A.positive!(p["max_v"], "charge ceiling")
    unless lo < hi, do: raise(ArgumentError, "invalid cell voltage range")

    %{
      z: z,
      t: t,
      u: u,
      entropy: entropy,
      reference: ref,
      rc: cap,
      r1: r1,
      charge: matrix(p["charge_ohm"], m, n, growth),
      discharge: matrix(p["discharge_ohm"], m, n, growth),
      q: 3600.0 * A.positive!(p["capacity_ah"], "cell capacity") * capacity,
      ns: c["series"] * 1.0,
      np: c["parallel"] * 1.0,
      min_v: lo,
      max_v: hi,
      charge_a: A.positive!(p["charge_a"], "charge current"),
      discharge_a: A.positive!(p["discharge_a"], "discharge current"),
      cw: window(p["charge_window_k"], t),
      dw: window(p["discharge_window_k"], t),
      direct: direct,
      ec:
        if(direct,
          do: 1.0,
          else: A.number!(c["charge_converter_efficiency"], "charge efficiency", 1.0e-12, 1)
        ),
      ed:
        if(direct,
          do: 1.0,
          else: A.number!(c["discharge_converter_efficiency"], "discharge efficiency", 1.0e-12, 1)
        ),
      reserve: 1.0 - A.number!(c["max_depth_of_discharge"], "depth", 0, 1),
      temperature: temp
    }
    |> Map.new(fn
      {k, v} when is_list(v) -> {k, List.to_tuple(v)}
      pair -> pair
    end)
  end

  @doc false
  def native(m),
    do:
      Map.new(m, fn
        {k, v} when k in [:z, :u, :entropy, :charge, :discharge, :t, :r1] -> {k, Tuple.to_list(v)}
        pair -> pair
      end)

  defp vector(xs, n, a, b) do
    unless is_list(xs) and length(xs) == n, do: raise(ArgumentError, "inconsistent cell grid")
    Enum.map(xs, &A.number!(&1, "cell table", a, b))
  end

  defp axis(xs, a, b) do
    unless is_list(xs) and length(xs) in 2..128 and
             Enum.all?(Enum.chunk_every(xs, 2, 1, :discard), fn [x, y] -> x < y end),
           do: raise(ArgumentError, "invalid cell axis")

    vector(xs, length(xs), a, b)
  end

  defp window(xs, t) do
    [a, b] = vector(xs, 2, hd(t), List.last(t))
    if a > b, do: raise(ArgumentError, "invalid temperature window")
    {a, b}
  end

  defp matrix(rows, m, n, growth) do
    unless is_list(rows) and length(rows) == m,
      do: raise(ArgumentError, "inconsistent temperature grid")

    for row <- rows, x <- vector(row, n, 1.0e-9, 1.0e6), do: x * growth
  end

  def initial(c),
    do: %{
      "soc" => c["initial_soc"] * 1.0,
      "polarization_v" => Map.get(c, "initial_polarization_v", 0) * 1.0,
      "throughput_ah" => 0.0,
      "heat_j" => 0.0,
      "unserved_wh" => 0.0,
      "curtailed_wh" => 0.0
    }

  defp bracket(axis, x), do: bracket(axis, x, 0, tuple_size(axis) - 1)

  defp bracket(axis, x, lo, hi) when hi == lo + 1 do
    a = elem(axis, lo)
    {lo, (x - a) / (elem(axis, hi) - a)}
  end

  defp bracket(axis, x, lo, hi) do
    mid = div(lo + hi, 2)
    if x <= elem(axis, mid), do: bracket(axis, x, lo, mid), else: bracket(axis, x, mid, hi)
  end

  defp lerp(a, b, f), do: a + (b - a) * f
  defp at(xs, i, f), do: lerp(elem(xs, i), elem(xs, i + 1), f)

  @doc false
  def properties(m, z) do
    {i, f} = bracket(m.z, z)
    k = m.row * tuple_size(m.z) + i
    r = lerp(at(m.rs, k, f), at(m.rs, k + tuple_size(m.z), f), m.fraction)
    e = at(m.entropy, i, f)
    u = at(m.u, i, f) + m.delta * e
    {u, r, e, i}
  end

  defp smaller({x, _} = a, {y, _} = b), do: if(x <= y, do: a, else: b)

  defp current(m, z, v) do
    {u, r, e, j} = properties(m, z)
    x = u - v

    {a, reason} =
      cond do
        m.blocked ->
          {0.0, :temperature}

        m.p > 0 and z <= 0 ->
          {0.0, :empty}

        m.p < 0 and (x >= m.max_v or z >= 1) ->
          {0.0, :ceiling}

        m.p > 0 ->
          smaller(
            {m.discharge_a, :current},
            smaller({max(0.0, x / (2 * r)), :peak}, {max(0.0, (x - m.min_v) / r), :cutoff})
          )

        true ->
          smaller({m.charge_a, :current}, {max(0.0, (m.max_v - x) / r), :cv})
      end

    limit = if m.p > 0, do: a, else: -a
    available = limit * (x - limit * r)
    limited = if m.p > 0, do: available < m.p, else: available > m.p

    i =
      cond do
        m.p == 0 -> 0.0
        limited -> limit
        true -> 2 * m.p / (x + :math.sqrt(max(0.0, x * x - 4 * r * m.p)))
      end

    {i, if(limited, do: reason, else: :power), u, r, e, j, available}
  end

  @doc false
  def relax(%{rp: r}, _, _, _) when r == 0, do: {0.0, 0.0, 0.0}

  def relax(m, v, i, h) do
    a = i * m.rp
    b = v - a
    d = decay(h / m.tau)
    mean = a + b * d * m.tau / h
    heat = (a * a * h + 2 * a * b * m.tau * d + b * b * m.tau * d * (2 - d) / 2) / m.rp
    {v + (a - v) * d, mean, max(0.0, heat)}
  end

  defp decay(x) when x < 1.0e-5, do: x * (1 - x * (0.5 - x / 6))
  defp decay(x), do: 1 - :math.exp(-x)
  defp clamp(z), do: max(0.0, min(1.0, z))

  @doc false
  def initial_discharge_w(m, state) do
    {point, _} = operating_point(m, m.temperature, -1.0)
    {_, _, _, _, _, _, available} = current(point, state["soc"], state["polarization_v"])
    available * point.scale * m.ed
  rescue
    ArithmeticError -> :unknown
  catch
    :domain -> :unknown
  end

  @doc false
  def operating_point(m, temp, net) do
    unless is_number(temp) and temp >= elem(m.t, 0) and temp <= elem(m.t, tuple_size(m.t) - 1),
      do: throw(:domain)

    {row, f} = bracket(m.t, temp)
    rp = at(m.r1, row, f)
    {lo, hi} = if net < 0, do: m.dw, else: m.cw
    margin = min(temp - lo, hi - temp)
    scale = m.ns * m.np
    p = if net < 0, do: -net / m.ed / scale, else: -net * m.ec / scale

    m =
      Map.merge(m, %{
        row: row,
        fraction: f,
        delta: temp - m.reference,
        rp: rp,
        tau: rp * m.rc,
        rs: if(net < 0, do: m.discharge, else: m.charge),
        blocked: margin < 0,
        p: p,
        temp: temp,
        scale: scale
      })

    {m, margin}
  end

  def step(state, m, temp, net, dt) do
    {m, margin} = operating_point(m, temp, net)

    s = %{
      z: state["soc"],
      v: state["polarization_v"],
      heat: 0.0,
      ah: 0.0,
      miss: 0.0,
      spill: 0.0,
      count: 0,
      time: 0.0,
      crossing: :null,
      reason: :null,
      margin: 1.0e308,
      amps: 0.0,
      volts: 0.0,
      cv: 0
    }

    a = advance(m, s, dt)

    next = %{
      state
      | "soc" => a.z,
        "polarization_v" => a.v,
        "throughput_ah" => state["throughput_ah"] + a.ah,
        "heat_j" => state["heat_j"] + a.heat,
        "unserved_wh" => state["unserved_wh"] + a.miss,
        "curtailed_wh" => state["curtailed_wh"] + a.spill
    }

    checks = [
      check("battery_reserve", min(s.z, a.z) - m.reserve, "1"),
      check("battery_energy_supply", -a.miss, "Wh")
    ]

    checks =
      if net < 0 and dt > 0 do
        checks ++
          [
            check("battery_discharge_temperature", margin, "K"),
            %{
              check("battery_discharge_capability", a.margin, "W")
              | details: %{"reason" => a.reason, "crossing_offset_s" => a.crossing}
            }
          ]
      else
        checks
      end

    metrics = %{
      "cell_temperature_k" => temp,
      "terminal_v" => a.volts,
      "current_a" => a.amps,
      "heat_j" => a.heat,
      "substeps" => a.count,
      "cv_substeps" => a.cv,
      "capability_crossing_offset_s" => a.crossing
    }

    {:ok, next, Result.build(checks, if(dt > 0, do: metrics, else: %{}))}
  rescue
    ArithmeticError -> unknown(state)
  catch
    :domain -> unknown(state)
  end

  @doc false
  def unknown(state),
    do:
      {:ok, state,
       Result.build(
         [%CheckResult{id: "battery_circuit_inputs_or_integration", status: :unknown}],
         %{}
       )}

  @doc false
  def check(id, x, unit),
    do: %CheckResult{
      id: id,
      status: if(x < 0, do: :violated, else: :supported),
      margin: x,
      margin_unit: unit
    }

  defp advance(_, s, dt) when s.time >= dt, do: s
  defp advance(_, s, _) when s.count >= 4096, do: throw(:domain)

  defp advance(m, s, dt) do
    start = current(m, s.z, s.v)
    {_, mode, _, r, _, _, _} = start
    h = dt - s.time

    h =
      cond do
        mode == :cutoff and m.rp > 0 -> min(h, 0.1 * m.tau * r / (r + m.rp))
        mode == :cutoff -> min(h, 1.0)
        true -> h
      end

    next = piece(m, s, start, h, 0.0, nil, min(1.0e-5, max(1.0e-10, h * 1.0e-9)))
    if next.time <= s.time, do: throw(:domain)
    advance(m, next, dt)
  end

  defp mean_decay(x) when x == 0, do: 1.0
  defp mean_decay(x), do: decay(x) / x

  # During CV, R i + v = U - Vmax. Differentiating gives a homogeneous
  # two-state linear system in (i,v). Evaluate its two real decay modes
  # and use terminal work minus capacitor storage to integrate both losses.
  @doc false
  def taper(m, v, i, r, j, h) do
    za = elem(m.z, j)
    zb = elem(m.z, j + 1)
    k = (elem(properties(m, zb), 0) - elem(properties(m, za), 0)) / (zb - za) / m.q

    {avg, w} =
      if m.rp == 0 do
        {i * mean_decay(k * h / r), 0.0}
      else
        a = (k + m.rp / m.tau) / r
        b = 1 / m.tau
        gap = :math.sqrt((a - b) * (a - b) + 4 * m.rp * b * b / r)
        fast = (a + b + gap) / 2
        slow = k * b / (r * fast)
        di = -a * i + b * v / r
        dv = (m.rp * i - v) * b
        fi = -(di + slow * i) / gap
        fv = -(dv + slow * v) / gap
        x = slow * h
        y = fast * h
        {(i - fi) * mean_decay(x) + fi * mean_decay(y), v - (v - fv) * decay(x) - fv * decay(y)}
      end

    work = avg * h * (r * i + v - k * avg * h / 2)
    {avg, w, max(0.0, work - m.rc * (w - v) * (w + v) / 2)}
  end

  # Bisect changes of regime. Within a smooth piece use the predicted
  # midpoint SOC and the exact mean RC voltage under the starting current.
  defp piece(m, s, {i, mode, _, r, _, j, available} = start, h, lo, hi, tol) do
    {_, mean, _} = relax(m, s.v, i, h)
    mid = clamp(s.z - i * h / (2 * m.q))
    {a, kind, _, res, e, _, _} = current(m, mid, mean)

    {a, v, avg, irreversible} =
      if mode == :cv do
        {predicted, _, _} = taper(m, s.v, i, r, j, h)
        {_, resistance, _, _} = properties(m, clamp(s.z - predicted * h / (2 * m.q)))

        {amps, w, joules} =
          taper(m, s.v, if(r == resistance, do: i, else: i * r / resistance), resistance, j, h)

        {amps, w, 0.0, joules}
      else
        {w, avg, loss} = relax(m, s.v, a, h)
        {a, w, avg, a * a * res * h + loss}
      end

    raw = s.z - a * h / m.q
    z = clamp(raw)
    {last, finish, u, _, _, k, cap} = current(m, z, v)

    # Keep one bracket for the whole event. A linear SOC prediction
    # locates a knot directly under CC. Recheck it with corrected current.
    event = mode != kind or mode != finish or j != k or raw != z

    cond do
      event and h - lo > tol ->
        knot = elem(m.z, if(a > 0, do: j, else: j + 1))
        estimate = if is_nil(hi) and a != 0 and (j != k or raw != z), do: (s.z - knot) * m.q / a

        trial =
          if is_number(estimate) and estimate > lo and estimate < h,
            do: estimate,
            else: (lo + h) / 2

        if trial <= lo or trial >= h, do: throw(:domain)
        piece(m, s, start, trial, lo, h, tol)

      not event and is_number(hi) ->
        trial = if hi - h <= tol, do: hi, else: (h + hi) / 2
        if trial <= h, do: throw(:domain)
        piece(m, s, start, trial, h, hi, tol)

      true ->
        limited = mode != :power

        delivered =
          cond do
            not limited -> m.p
            mode == :cv -> a * m.max_v
            true -> a * (elem(properties(m, clamp((s.z + z) / 2)), 0) - avg) - a * a * res
          end

        gap = (m.p - delivered) * m.scale * h / 3600
        margin = (min(available, cap) - m.p) * m.scale * m.ed
        first = m.p > 0 and limited and s.crossing == :null
        entropy = if mode == :cv, do: elem(properties(m, (s.z + z) / 2), 2), else: e
        heat = (irreversible - a * m.temp * entropy * h) * m.scale

        %{
          s
          | z: z,
            v: v,
            heat: s.heat + heat,
            ah: s.ah + abs(a) * m.np * h / 3600,
            miss: s.miss + if(m.p > 0, do: max(0.0, gap * m.ed), else: 0.0),
            spill: s.spill + if(m.p < 0, do: max(0.0, -gap / m.ec), else: 0.0),
            margin: min(s.margin, margin),
            time: s.time + h,
            count: s.count + 1,
            crossing: if(first, do: s.time, else: s.crossing),
            reason: if(first, do: Atom.to_string(mode), else: s.reason),
            amps: last * m.np,
            volts: (u - v - last * elem(properties(m, z), 1)) * m.ns,
            cv: s.cv + if(mode == :cv, do: 1, else: 0)
        }
    end
  end
end
