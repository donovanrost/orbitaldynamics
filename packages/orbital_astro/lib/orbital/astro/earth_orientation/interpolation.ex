defmodule Orbital.Astro.EarthOrientation.Interpolation do
  @moduledoc false
  @zero {0.0, 0.0, 0.0}
  def sample(samples, tt, first, h, rates?) do
    {k, w, f} = stencil(tt, first, h)

    if rates?,
      do: both(samples, k, w, derivatives(f, h), @zero, @zero),
      else: {weighted(samples, k, w, @zero), @zero}
  end

  defp both(_, _, [], [], v, r), do: {v, r}

  defp both(samples, k, [w | ws], [d | ds], {x, y, s}, {dx, dy, dz}) do
    {a, b, c} = elem(samples, k)

    both(
      samples,
      k + 1,
      ws,
      ds,
      {x + w * a, y + w * b, s + w * c},
      {dx + d * a, dy + d * b, dz + d * c}
    )
  end

  # Analytic derivatives of the same cardinal polynomials, including at knots.
  defp derivatives(f, h),
    do: [
      ((((5 * f - 20) * f + 15) * f + 10) * f - 6) / (-120 * h),
      ((((5 * f - 16) * f - 3) * f + 32) * f - 12) / (24 * h),
      ((((5 * f - 12) * f - 15) * f + 30) * f + 4) / (-12 * h),
      ((((5 * f - 8) * f - 21) * f + 16) * f + 12) / (12 * h),
      ((((5 * f - 4) * f - 21) * f + 2) * f + 6) / (-24 * h),
      ((5 * f * f - 15) * f * f + 4) / (120 * h)
    ]

  def stencil(tt, first, h) do
    # Keep the fractional argument independent of the prepared span.
    index = floor(tt / h)
    k = index - floor(first / h)
    f = (tt - index * h) / h
    # Six cardinal basis polynomials at knots -2,-1,0,1,2,3.
    weights = [
      -(f + 1) * f * (f - 1) * (f - 2) * (f - 3) / 120,
      (f + 2) * f * (f - 1) * (f - 2) * (f - 3) / 24,
      -(f + 2) * (f + 1) * (f - 1) * (f - 2) * (f - 3) / 12,
      (f + 2) * (f + 1) * f * (f - 2) * (f - 3) / 12,
      -(f + 2) * (f + 1) * f * (f - 1) * (f - 3) / 24,
      (f + 2) * (f + 1) * f * (f - 1) * (f - 2) / 120
    ]

    {k, weights, f}
  end

  def weighted(_, _, [], sum), do: sum

  def weighted(samples, k, [w | rest], {x, y, s}) do
    {a, b, c} = elem(samples, k)
    weighted(samples, k + 1, rest, {x + w * a, y + w * b, s + w * c})
  end
end
