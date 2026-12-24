defmodule Orbital.Attitude.Articulation do
  @moduledoc """
  Predictive, sampled solar-array guidance. Angles are in degrees, time in
  seconds. Axes are ordered from the bus outwards in the zero-angle frame.
  Each command is held for an interval, with continuous angle and rate.
  """
  alias Orbital.Foundation.{Arguments, Quaternion}
  alias Orbital.Foundation.Vector3, as: V
  alias Orbital.Attitude.Profile
  @rad :math.pi() / 180
  @eps 1.0e-12
  @rewind_band 0.01
  @fields ~w(axis_body min_deg max_deg max_rate_deg_s max_accel_deg_s2 initial_deg park_deg)

  def new!(normal, %{"joints" => js} = config) when is_list(js) and length(js) in 1..2 do
    unless Map.keys(config) -- ~w(joints command) == [],
      do: raise(ArgumentError, "unknown drive field")

    n = Arguments.unit!(normal, "zero normal")
    joints = Enum.map(js, &joint!/1)

    case joints do
      [%{axis: a}] ->
        if V.norm(V.cross(a, n)) < 1.0e-9,
          do: raise(ArgumentError, "joint axis parallel to panel normal")

      [%{axis: a}, %{axis: b}] ->
        if abs(V.dot(a, b)) > 1.0e-9 or abs(V.dot(n, b)) > 1.0e-9,
          do: raise(ArgumentError, "inner axis must be perpendicular to outer axis and normal")
    end

    %{
      normal: n,
      joints: joints,
      command: command!(joints, Map.get(config, "command", %{"kind" => "track"}))
    }
  end

  def new!(_, _), do: raise(ArgumentError, "expected one or two drive joints")

  defp joint!(j) do
    unless is_map(j) and Enum.sort(Map.keys(j)) == Enum.sort(@fields),
      do: raise(ArgumentError, "invalid drive joint")

    lo = angle(j["min_deg"])
    hi = angle(j["max_deg"])
    unless lo < hi, do: raise(ArgumentError, "unordered drive stops")

    %{
      axis: Arguments.unit!(j["axis_body"], "joint axis"),
      lo: lo,
      hi: hi,
      speed: Arguments.positive!(j["max_rate_deg_s"], "joint speed"),
      accel: Arguments.positive!(j["max_accel_deg_s2"], "joint acceleration"),
      initial: Arguments.number!(j["initial_deg"], "initial", lo, hi),
      park: Arguments.number!(j["park_deg"], "park", lo, hi)
    }
  end

  defp angle(x), do: Arguments.number!(x, "joint angle", -1.0e6, 1.0e6)

  def command!(js, %{"kind" => "track"} = c) when map_size(c) == 1,
    do: {:track, List.duplicate(0.0, length(js))}

  def command!(js, %{"kind" => "track", "offset_deg" => xs} = c)
      when map_size(c) == 2 and length(xs) == length(js), do: {:track, Enum.map(xs, &angle/1)}

  def command!(js, %{"kind" => "fixed", "angles_deg" => xs} = c)
      when map_size(c) == 2 and length(xs) == length(js),
      do:
        {:fixed, Enum.zip_with(js, xs, fn j, x -> Arguments.number!(x, "fixed", j.lo, j.hi) end)}

  def command!(js, %{"kind" => "park"} = c) when map_size(c) == 1,
    do: {:park, Enum.map(js, & &1.park)}

  def command!(js, %{"kind" => "hold"} = c) when map_size(c) == 1,
    do: {:hold, List.duplicate(nil, length(js))}

  def command!(_, _), do: raise(ArgumentError, "invalid array command or joint count")
  def initial(d), do: Enum.map(d.joints, &{&1.initial, 0.0})

  defp rotate(a, n, x) do
    c = :math.cos(x * @rad)
    s = :math.sin(x * @rad)
    V.add(V.add(V.scale(n, c), V.scale(V.cross(a, n), s)), V.scale(a, V.dot(a, n) * (1 - c)))
  end

  def normal(d, angles) when length(angles) == length(d.joints),
    do: List.foldr(Enum.zip(d.joints, angles), d.normal, fn {j, x}, n -> rotate(j.axis, n, x) end)

  @doc "Returns the body normal and its time derivative in body coordinates."
  def forward(d, state) when length(state) == length(d.joints) do
    List.foldr(Enum.zip(d.joints, state), {d.normal, {0.0, 0.0, 0.0}}, fn {j, {x, v}}, {n, r} ->
      m = rotate(j.axis, n, x)
      {m, V.add(rotate(j.axis, r, x), V.scale(V.cross(j.axis, m), v * @rad))}
    end)
  end

  defp clamp(x, j), do: min(j.hi, max(j.lo, x))

  defp copy(x, j, p) do
    lo = ceil((j.lo - x) / 360)
    hi = floor((j.hi - x) / 360)
    if lo <= hi, do: clamp(x + 360 * min(hi, max(lo, round((p - x) / 360))), j)
  end

  defp direction(y, x), do: :math.atan2(y, x) / @rad
  defp derivative(x, y, dx, dy), do: (x * dy - y * dx) / (x * x + y * y) / @rad

  # On each edge the objective is constant + x cos(theta) + y sin(theta).
  defp hinge(j, n, s, ds, p) do
    a = j.axis
    u = V.subtract(n, V.scale(a, V.dot(n, a)))
    v = V.cross(a, n)
    x = V.dot(s, u)
    y = V.dot(s, v)
    r = :math.sqrt(x * x + y * y)
    ideal = V.dot(s, a) * V.dot(n, a) + r

    if r < @eps do
      {p, 0.0, ideal, false, true}
    else
      theta = direction(y, x)

      case copy(theta, j, p) do
        nil ->
          t =
            if :math.cos((theta - j.lo) * @rad) >= :math.cos((theta - j.hi) * @rad),
              do: j.lo,
              else: j.hi

          {t, 0.0, ideal, true, false}

        t ->
          {t, if(ds, do: derivative(x, y, V.dot(ds, u), V.dot(ds, v)), else: 0.0), ideal, false,
           false}
      end
    end
  end

  @doc "Travel-limited angles and smooth-branch rates for a unit body ray and optional derivative. Returns {angles,rates,unlimited cosine,travel limited?,singular?}."
  def solve(d, s, state, ds \\ nil)

  def solve(d, s, state, ds), do: optimum(d, s, state, ds, 0.0)

  defp optimum(%{joints: [j], normal: n}, s, [{p, _}], ds, band) do
    {x, v, c, l, g} = hinge(j, n, s, ds, p)
    # Only the executed reference has a deadband. The mathematical solve
    # always returns the highest cosine, including on the travel boundary.
    x =
      if l and band > 0 do
        near = if abs(j.lo - p) <= abs(j.hi - p), do: j.lo, else: j.hi

        if V.dot(rotate(j.axis, n, x), s) - V.dot(rotate(j.axis, n, near), s) <= band,
          do: near,
          else: x
      else
        x
      end

    {[x], [v], min(1.0, c), l, g}
  end

  defp optimum(%{joints: [j, k], normal: n} = d, s, [{p, _}, {q, _}], ds, band) do
    a = j.axis
    b = k.axis
    u = V.cross(b, a)
    x = V.dot(s, u)
    y = V.dot(s, b)
    z = V.dot(s, a)
    r = :math.sqrt(x * x + y * y)

    if r < @eps do
      {t, v, _, l, _} = hinge(k, n, rotate(a, s, -p), ds && rotate(a, ds, -p), q)
      {[p, t], [0.0, v], 1.0, l, true}
    else
      az = direction(y, x)
      el = direction(z, r)
      bias = direction(V.dot(n, a), V.dot(n, u))

      branches =
        for {h, e, sign} <- [{az, bias - el, -1}, {az + 180, bias + el - 180, 1}],
            t = copy(h, j, p),
            w = copy(e, k, q),
            do: {abs(t - p) + abs(w - q), t, w, sign}

      case branches do
        [] ->
          edges(d, s, ds, p, q, band)

        _ ->
          {_, t, w, sign} = Enum.min(branches)

          rates =
            if ds do
              dx = V.dot(ds, u)
              dy = V.dot(ds, b)

              [
                derivative(x, y, dx, dy),
                sign * derivative(r, z, (x * dx + y * dy) / r, V.dot(ds, a))
              ]
            else
              [0.0, 0.0]
            end

          {[t, w], rates, 1.0, false, false}
      end
    end
  end

  defp edges(%{joints: [j, k], normal: n} = d, s, ds, p, q, band) do
    outer =
      for t <- [j.lo, j.hi] do
        {w, v, _, _, _} = hinge(k, n, rotate(j.axis, s, -t), ds && rotate(j.axis, ds, -t), q)
        {[t, w], [0.0, v]}
      end

    inner =
      for w <- [k.lo, k.hi] do
        {t, v, _, _, _} = hinge(j, rotate(k.axis, n, w), s, ds, p)
        {[t, w], [v, 0.0]}
      end

    edges =
      for {[t, w] = xs, vs} <- outer ++ inner,
          do: {V.dot(normal(d, xs), s), abs(t - p) + abs(w - q), xs, vs}

    best = Enum.max(Enum.map(edges, &elem(&1, 0)))

    {_, _, angles, rates} =
      edges
      |> Enum.filter(&(best - elem(&1, 0) <= band))
      |> Enum.min_by(fn {c, distance, _, _} -> {distance, -c} end)

    {angles, rates, 1.0, true, false}
  end

  @doc "Plan a minimum-time move to rest. A nil goal brakes immediately."
  def move(j, {x, v}, goal) do
    a = j.accel
    stop = x + v * abs(v) / (2 * a)
    target = clamp(goal || stop, j)
    # Direct braking avoids a spurious reversal when the stopping distance
    # rounds to a fraction of an ulp at a large winding angle.
    if is_nil(goal) or target == stop do
      {x, v, target, if(v < 0, do: -a, else: a), v, 0.0, 0.0, abs(v) / a}
    else
      trapezoid(j, x, v, target, stop)
    end
  end

  defp trapezoid(j, x, v, target, stop) do
    a = j.accel
    sign = if target >= stop, do: 1.0, else: -1.0
    u = sign * v
    d = sign * (target - x)
    peak = min(j.speed, :math.sqrt(max(0.0, a * d + v * v / 2)))
    first = max(0.0, (peak - u) / a)

    coast =
      if peak == j.speed, do: max(0.0, (d - (peak * peak - v * v / 2) / a) / peak), else: 0.0

    {x, v, target, sign * a, sign * peak, first, first + coast, first + coast + peak / a}
  end

  @doc "Evaluate a move at local seconds, returning angle, rate, acceleration and phase."
  def at({x, v, target, a, w, t1, t2, t3}, t) when t >= 0 do
    cond do
      t < t1 -> {x + t * (v + 0.5 * a * t), v + a * t, a, :accelerate}
      t < t2 -> {target - w * (t2 - t + 0.5 * (t3 - t2)), w, 0.0, :coast}
      t < t3 -> {target - 0.5 * a * (t3 - t) * (t3 - t), a * (t3 - t), -a, :brake}
      true -> {target, 0.0, 0.0, :rest}
    end
  end

  def peaks({_, v, _, a, w, t1, t2, t3}, dt) do
    speed = if dt < t1, do: abs(v + a * dt), else: abs(w)
    {max(abs(v), speed), if(t1 > 0 or (dt > t2 and t3 > t2), do: abs(a), else: 0.0)}
  end

  def advance(d, state, s, dt, override \\ nil) when dt > 0 do
    {kind, values} = if override, do: command!(d.joints, override), else: d.command
    {xs, _, ideal, limited, singular} = optimum(d, s, state, nil, @rewind_band)

    {goals, travel} =
      if kind == :track do
        requested = Enum.zip_with(xs, values, &+/2)
        requested = if singular, do: List.replace_at(requested, 0, nil), else: requested
        goals = Enum.zip_with(requested, d.joints, fn x, j -> if x, do: clamp(x, j) end)
        {goals, limited or goals != requested}
      else
        {values, false}
      end

    moves = Enum.zip_with([d.joints, state, goals], fn [j, p, g] -> move(j, p, g) end)

    commanded = kind != :track or Enum.any?(values, &(&1 != 0))

    target =
      if travel or commanded or singular do
        V.dot(normal(d, Enum.map(moves, &elem(&1, 2))), s)
      else
        ideal
      end

    final =
      for m <- moves do
        {x, v, _, _} = at(m, dt)
        {x, v}
      end

    %{
      moves: moves,
      final: final,
      ideal: ideal,
      target: target,
      travel: travel and ideal - max(0.0, target) > 1.0e-6,
      singular: singular and kind == :track,
      commanded: commanded,
      mid: Enum.map(moves, &at(&1, dt / 2))
    }
  end

  @doc "Build from contiguous {start, stop, unit body ray, command or nil} samples."
  def timeline(d, [{start, _, _, _} | _] = samples) do
    {rows, _} =
      Enum.map_reduce(samples, {start, initial(d)}, fn {a, b, s, c}, {last, state} ->
        unless a == last and b > a, do: raise(ArgumentError, "noncontiguous guidance")
        step = advance(d, state, Arguments.unit!(s, "Sun ray"), b - a, c)
        {{a, b, step.moves}, {b, step.final}}
      end)

    rows
  end

  @doc "As timeline/2, with inertial rays and midpoint attitudes from a profile."
  def from_profile(d, profile, source, samples) do
    ts = for {a, b, _, _} <- samples, do: a + (b - a) / 2

    with {:ok, poses} <- Profile.evaluate_many(profile, source, ts) do
      rows =
        Enum.zip_with(samples, poses, fn {a, b, s, c}, p ->
          {a, b, Quaternion.rotate(Quaternion.inverse(p.quaternion), s), c}
        end)

      {:ok, timeline(d, rows)}
    end
  end

  def evaluate([{a, b, ms} | rest], t) when t >= a and (t < b or (rest == [] and t == b)),
    do: {:ok, Enum.map(ms, &at(&1, t - a))}

  def evaluate([{_, b, _} | rest], t) when t >= b, do: evaluate(rest, t)
  def evaluate(_, _), do: {:unknown, :outside_guidance}
end
