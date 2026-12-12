defmodule Orbital.Astro.Environment.Shadow.DiscUnion do
  @moduledoc false

  # Integrate the visible parts of the unit solar disc. Between adjacent
  # breakpoints the ordering of the upper and lower circular arcs is fixed.
  def visible([sun, first, second] = circles) do
    bounds = for {x, _, r} <- circles, edge <- [x - r, x + r], do: edge

    cuts =
      (bounds ++
         intersections(sun, first) ++ intersections(sun, second) ++ intersections(first, second))
      |> Enum.filter(&(&1 >= -1 and &1 <= 1))
      |> Enum.uniq()
      |> Enum.sort()

    area =
      Enum.chunk_every(cuts, 2, 1, :discard)
      |> Enum.reduce(0.0, fn [lo, hi], sum ->
        mid = (lo + hi) / 2

        arcs =
          for {x, y, r} = circle <- circles, abs(mid - x) < r, sign <- [-1, 1] do
            {y + sign * :math.sqrt(max(0.0, (r - mid + x) * (r + mid - x))), circle, sign}
          end
          |> Enum.sort()

        strips = Enum.chunk_every(arcs, 2, 1, :discard)

        Enum.reduce(strips, sum, fn [{yl, cl, sl}, {yh, ch, sh}], acc ->
          y = (yl + yh) / 2

          if yh > yl and inside?(sun, mid, y) and not inside?(first, mid, y) and
               not inside?(second, mid, y) do
            acc + integral(ch, sh, lo, hi) - integral(cl, sl, lo, hi)
          else
            acc
          end
        end)
      end)

    max(0.0, min(1.0, area / :math.pi()))
  end

  defp inside?({x, y, r}, u, v), do: (u - x) * (u - x) + (v - y) * (v - y) < r * r

  defp intersections({x, y, r}, {u, v, s}) do
    dx = u - x
    dy = v - y
    d = :math.sqrt(dx * dx + dy * dy)

    if d == 0 or d >= r + s or d <= abs(r - s) do
      []
    else
      along = ((r - s) * (r + s) + d * d) / (2 * d)
      height = :math.sqrt(max(0.0, (r - along) * (r + along)))
      base = x + along * dx / d
      [base - height * dy / d, base + height * dy / d]
    end
  end

  defp integral({x, y, r}, sign, lo, hi) do
    left = max(-1.0, min(1.0, (lo - x) / r))
    right = max(-1.0, min(1.0, (hi - x) / r))
    y * (hi - lo) + sign * r * r / 2 * (primitive(right) - primitive(left))
  end

  defp primitive(t), do: t * :math.sqrt(max(0.0, 1 - t * t)) + :math.asin(t)
end
