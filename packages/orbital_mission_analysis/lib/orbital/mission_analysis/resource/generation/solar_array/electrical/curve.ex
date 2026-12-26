defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Electrical.Curve do
  @moduledoc """
  Single-diode strings. Currents are positive out of the array. The independent
  variable inside a group is the junction voltage of one cell, before series loss.
  """

  # A group is {series cells, photocurrent, shunt conductance, I0, a, upper u}.
  # Equal illumination across all groups lets us collapse the entire string.
  def string(s, flux) do
    groups =
      for {n, transmission} <- s.groups do
        ratio = flux * transmission / s.reference
        il = s.il * ratio
        hi = s.a * :math.log(1.0 + il / s.i0)
        {n, il, ratio / s.shunt, s.i0, s.a, hi}
      end

    branch = %{groups: groups, r: s.r, rs: s.rs, block: s.block, bypass: s.bypass, count: s.count}

    if length(groups) == 1 do
      branch
    else
      knees =
        for {n, _, _, _, _, _} = g <- groups do
          i = at_voltage(g, n * s.rs, -s.bypass)
          {elem(voltage(branch, i), 0), i, g}
        end

      Map.merge(branch, %{cutoff: elem(voltage(branch, 0.0), 0), knees: knees})
    end
  end

  # Return current and the first two derivatives with respect to u.
  defp diode({_, il, conductance, i0, a, _}, u) do
    e = :math.exp(u / a)
    slope = i0 * e / a
    {il - i0 * (e - 1.0) - conductance * u, -slope - conductance, -slope / a}
  end

  # All residuals cross from positive to negative. A Newton proposal outside
  # the bracket is discarded. Keep the final bisections for ill-conditioned knees.
  @doc false
  def root(lo, hi, x, f, left \\ 80) do
    {y, d} = f.(x)
    {a, b} = if y > 0, do: {x, hi}, else: {lo, x}
    next = if d < 0, do: x - y / d, else: nil

    cond do
      y == 0 or left == 0 or (is_number(next) and abs(next - x) <= 2.0e-14 * abs(x)) -> x
      b - a <= 2.0e-15 * max(1.0e-8, abs(x)) -> (a + b) * 0.5
      left > 55 and is_number(next) and a < next and next < b -> root(a, b, next, f, left - 1)
      true -> root(a, b, (a + b) * 0.5, f, left - 1)
    end
  end

  defp at_voltage({n, il, _, _, _, hi} = g, r, v) do
    cond do
      il == 0 or v >= n * hi ->
        0.0

      r == 0 ->
        max(0.0, elem(diode(g, v / n), 0))

      true ->
        upper = if v < 0, do: hi, else: min(hi, (v + r * il) / n)

        u =
          root(v / n, upper, upper, fn u ->
            {i, d, _} = diode(g, u)
            {v + r * i - n * u, r * d - n}
          end)

        max(0.0, elem(diode(g, u), 0))
    end
  end

  # Invert the diode only down to the bypass clamp. For a completely
  # dark group the right-hand limit at zero string current is -Vb.
  defp group({_, il, _, _, _, _}, _, vb, _) when il == 0, do: {-vb, 0.0, 0.0}

  defp group({n, il, k, i0, a, hi} = g, i, vb, rs) do
    lo = rs * i - vb / n

    if lo >= hi or i > elem(diode(g, lo), 0) do
      {-vb, 0.0, 0.0}
    else
      gap = il - i
      start = if gap <= 0, do: 0.0, else: min(gap / k, a * :math.log(1.0 + gap / i0))

      u =
        root(lo, hi, start, fn u ->
          {_, d, _} = diode(g, u)
          {gap - i0 * (:math.exp(u / a) - 1.0) - k * u, d}
        end)

      {_, d, d2} = diode(g, u)
      {n * (u - rs * i), n * (1.0 / d - rs), -n * d2 / (d * d * d)}
    end
  end

  @doc "Positive-current branch voltage and its first two current derivatives."
  def voltage(s, i) do
    Enum.reduce(s.groups, {-s.block - s.r * i, -s.r, 0.0}, fn g, {v, d, d2} ->
      {u, p, q} = group(g, i, s.bypass, s.rs)
      {v + u, d + p, d2 + q}
    end)
  end

  defp branch(%{groups: [g]} = s, v), do: direct(g, s.r, v + s.block)
  defp branch(%{cutoff: cutoff}, v) when v >= cutoff, do: {0.0, 0.0, 0.0}

  defp branch(s, v) do
    # Between knees only the conducting groups vary with string current.
    {lo, hi, active} =
      Enum.reduce(s.knees, {0.0, :infinity, []}, fn {knee, amps, g}, {lo, hi, active} ->
        if v >= knee and elem(g, 1) > 0,
          do: {lo, min(hi, amps), [g | active]},
          else: {max(lo, amps), hi, active}
      end)

    case active do
      [] ->
        {0.0, 0.0, 0.0}

      [g] ->
        direct(g, s.r + elem(g, 0) * s.rs, v + s.block + (length(s.groups) - 1) * s.bypass)

      [_, _] when length(s.groups) == 2 ->
        pair(s, v, hi)

      _ ->
        i =
          root(lo, hi, hi, fn i ->
            {u, d, _} = voltage(s, i)
            {u - v, d}
          end)

        {_, d, d2} = voltage(s, i)
        {i, 1.0 / d, -d2 / (d * d * d)}
    end
  end

  defp direct(g, r, target) do
    i = at_voltage(g, r, target)

    if i > 0 do
      n = elem(g, 0)
      {_, d, d2} = diode(g, (target + r * i) / n)
      z = n - r * d
      {i, d / z, n * d2 / (z * z * z)}
    else
      {0.0, 0.0, 0.0}
    end
  end

  # With two conducting groups eliminate the second junction voltage by
  # Kirchhoff's law, leaving one strictly decreasing current residual.
  defp pair(s, v, hi) do
    [x, y] = s.groups
    {weak, strong} = if elem(x, 1) <= elem(y, 1), do: {x, y}, else: {y, x}
    n = elem(weak, 0)
    m = elem(strong, 0)
    r = s.r + (n + m) * s.rs
    target = v + s.block
    floor = elem(group(strong, hi, s.bypass, s.rs), 0) + m * s.rs * hi
    upper = min(elem(weak, 5), (target + r * hi - floor) / n)

    u =
      root(s.rs * hi - s.bypass / n, upper, upper, fn u ->
        {i, d, _} = diode(weak, u)
        other = (target + r * i - n * u) / m

        if other > elem(strong, 5) do
          {1.0, 0.0}
        else
          {j, e, _} = diode(strong, other)
          {i - j, d - e * (r * d - n) / m}
        end
      end)

    {i, d, d2} = diode(weak, u)
    {_, e, e2} = diode(strong, (target + r * i - n * u) / m)
    p = n / d + m / e - r
    q = -n * d2 / (d * d * d) - m * e2 / (e * e * e)
    {max(0.0, i), 1.0 / p, -q / (p * p * p)}
  end

  @doc false
  def parallel(strings, v) do
    Enum.reduce(strings, {0.0, 0.0, 0.0}, fn s, {i, d, d2} ->
      {x, p, q} = branch(s, v)
      {i + s.count * x, d + s.count * p, d2 + s.count * q}
    end)
  end

  @doc "Available channel current at a prescribed terminal voltage."
  def current(strings, v), do: elem(parallel(strings, v), 0)

  @doc "Global maximum in a voltage window, returned as {volts, amperes}."
  def mpp([%{groups: [{n, il, _, _, _, hi} = g]} = s], low, high) do
    if il == 0 or n * hi <= s.block + low do
      {low, 0.0}
    else
      u =
        root(0.0, hi, hi, fn u ->
          {i, d, d2} = diode(g, u)
          w = n * u - s.block - 2.0 * s.r * i
          {n * i + w * d, 2.0 * (n - s.r * d) * d + w * d2}
        end)

      {i, _, _} = diode(g, u)
      v = n * u - s.block - s.r * i

      cond do
        v <= low -> {low, s.count * at_voltage(g, s.r, low + s.block)}
        v >= high -> {high, s.count * at_voltage(g, s.r, high + s.block)}
        true -> {v, s.count * max(0.0, i)}
      end
    end
  end

  def mpp(strings, low, high) do
    # Between blocking and bypass knees every active V(I) is decreasing
    # concave. Inversion and parallel addition preserve that property, so
    # P'' = 2 I' + V I'' <= 0. Compare all regimes, including window edges.
    knees =
      for s <- strings, v <- switches(s), v > low and v < high, do: v

    edges = Enum.sort(Enum.uniq([low, high | knees]))

    points =
      for [a, b] <- Enum.chunk_every(edges, 2, 1, :discard) do
        # Evaluate the derivatives just inside the regime. At either knee
        # the derivative of the neighbouring regime can have the opposite sign.
        slope = fn v ->
          {i, d, d2} = parallel(strings, v)
          {i + v * d, 2.0 * d + v * d2}
        end

        pad = (b - a) * 1.0e-12

        cond do
          elem(slope.(a + pad), 0) <= 0 -> a
          elem(slope.(b - pad), 0) >= 0 -> b
          true -> root(a, b, (a + b) * 0.5, slope)
        end
      end

    Enum.reduce(edges ++ points, {low, 0.0}, fn v, {x, y} = best ->
      i = current(strings, v)
      if v * i > x * y, do: {v, i}, else: best
    end)
  end

  @doc false
  def switches(%{knees: knees, cutoff: cutoff}), do: [cutoff | Enum.map(knees, &elem(&1, 0))]
  def switches(s), do: [elem(voltage(s, 0.0), 0)]
end
