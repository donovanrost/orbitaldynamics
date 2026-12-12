defmodule Orbital.Conjunction.Disc do
  @moduledoc false
  @sqrt2 :math.sqrt(2)
  @normal 1 / :math.sqrt(2 * :math.pi())
  @nodes (for k <- 1..64 do
            angle = k * :math.pi() / 65
            s = :math.sin(angle)
            {:math.cos(angle), s, s * :math.pi() / 65 * @normal}
          end)

  # The ordinary rule integrates along the major axis. A narrow minor-axis
  # distribution can produce an unresolved transition at a disc edge.
  def probability(_, _, _, _, r) when r == 0, do: 0.0

  def probability(x, z, sx, sz, r) do
    if r / sz <= 3 and r / sz * (z / sz) < 30 and r / sx * (x / sx) < 30 do
      sum = integrate(@nodes, x, z / sz, sx, sz, r, 0.0)

      min(1.0, sum * (r / sx))
    else
      segmented(x, z, sx, sz, r)
    end
  end

  defp integrate([], _, _, _, _, _, sum), do: sum

  defp integrate([{c, s, w} | rest], x, z_standard, sx, sz, r, sum) do
    u = (x + r * c) / sx
    term = w * :math.exp(-0.5 * u * u) * interval(z_standard, r * s / sz)
    integrate(rest, x, z_standard, sx, sz, r, sum + term)
  end

  # Integrate in standard deviations of the minor axis. Split at the normal
  # mass and where a chord meets the major-axis Gaussian. At ±39 the residual
  # normal probability is below the smallest representable double.
  defp segmented(x, z, sx, sz, r) do
    # The inscribed square supplies a positive lower bound. Outside ±12σ the
    # omitted mass is below 4e-33, hence negligible relative to this bound.
    half_side = r / @sqrt2
    lower = interval(x / sx, half_side / sx) * interval(z / sz, half_side / sz)
    limit = if lower > 1.0e-15, do: 12, else: 39
    lo = max(-limit, (z - r) / sz)
    hi = min(limit, (z + r) / sz)

    if lo >= hi do
      0.0
    else
      transitions =
        for k <- [-12, -6, -2, 0, 2, 6, 12],
            edge = abs(x + k * sx),
            edge < r,
            dz = :math.sqrt((r - edge) * (r + edge)),
            sign <- [-1, 1],
            do: (z + sign * dz) / sz

      points = [
        lo,
        hi | Enum.filter(Enum.to_list(-38..38//2) ++ transitions, &(&1 > lo and &1 < hi))
      ]

      f = fn u ->
        d = abs(u * sz - z)
        chord = :math.sqrt(max(0.0, (r - d) * (r + d)))
        @normal * :math.exp(-0.5 * u * u) * interval(x / sx, chord / sx)
      end

      points
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce(0.0, fn [a, b], acc -> acc + segment(f, a, b) end)
      |> min(1.0)
    end
  end

  # A cosine substitution smooths square-root endpoints. Composite Gaussian
  # quadrature then needs no absolute error tolerance even in very small tails.
  @legendre [
    {0.09501250983763744, 0.1894506104550685},
    {0.2816035507792589, 0.1826034150449236},
    {0.4580167776572274, 0.16915651939500254},
    {0.6178762444026438, 0.14959598881657673},
    {0.755404408355003, 0.12462897125553387},
    {0.8656312023878318, 0.09515851168249278},
    {0.9445750230732326, 0.06225352393864789},
    {0.9894009349916499, 0.027152459411754095}
  ]
  @smooth (for {v, w} <- @legendre, sign <- [-1, 1] do
             t = :math.pi() / 2 * (1 + sign * v)
             {(1 - :math.cos(t)) / 2, w * :math.pi() / 4 * :math.sin(t)}
           end)
  defp segment(f, a, b) do
    Enum.reduce(@smooth, 0.0, fn {p, w}, acc -> acc + w * f.(a + (b - a) * p) end) * (b - a)
  end

  defp interval(m, h) when h * (1 + m) < 1.0e-4 do
    2 * h * @normal * :math.exp(-0.5 * m * m) * (1 + (m * h * (m * h) - h * h) / 6)
  end

  defp interval(m, h) when m > h do
    0.5 * (:math.erfc((m - h) / @sqrt2) - :math.erfc((m + h) / @sqrt2))
  end

  defp interval(m, h), do: 0.5 * (:math.erf((h - m) / @sqrt2) + :math.erf((h + m) / @sqrt2))
end
