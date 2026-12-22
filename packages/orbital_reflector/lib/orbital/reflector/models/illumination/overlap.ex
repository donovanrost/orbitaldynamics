defmodule Orbital.Reflector.Models.Illumination.Overlap do
  @moduledoc false

  # Orient x along the displacement. The smaller chord switches at roots of
  # (1-b²/a²)x² - 2dx + b² + d² - r². The two primitives are scaled circles.
  def fraction(a, b, r, d) when a <= 0 or b <= 0 or d >= a + r, do: 0.0
  def fraction(a, b, r, d) when d + max(a, b) <= r, do: 1.0
  def fraction(a, b, r, d) when d + r <= min(a, b), do: r * r / (a * b)

  def fraction(a, b, r, d) do
    lo = max(-a, d - r)
    hi = min(a, d + r)
    k = 1 - b / a * (b / a)
    c = b * b + (d - r) * (d + r)
    disc = d * d - k * c

    roots =
      if disc >= 0 do
        q = d + :math.sqrt(disc)
        [if(q > 0, do: c / q), if(k != 0, do: q / k)]
      else
        []
      end

    points = [lo, hi | Enum.filter(roots, &(is_number(&1) and &1 > lo and &1 < hi))]

    area =
      points
      |> Enum.sort()
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reduce(0.0, fn [u, v], sum ->
        x = (u + v) / 2

        if (k * x - 2 * d) * x + c <= 0 do
          sum + a * b * (primitive(v / a) - primitive(u / a))
        else
          sum + r * r * (primitive((v - d) / r) - primitive((u - d) / r))
        end
      end)

    min(1.0, max(0.0, area / (:math.pi() * a * b)))
  end

  defp primitive(x) do
    t = min(1.0, max(-1.0, x))
    :math.asin(t) + t * :math.sqrt((1 - t) * (1 + t))
  end
end
