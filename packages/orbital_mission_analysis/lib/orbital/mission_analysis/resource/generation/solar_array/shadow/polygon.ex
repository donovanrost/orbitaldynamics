defmodule Orbital.MissionAnalysis.Resource.Generation.SolarArray.Shadow.Polygon do
  @moduledoc false
  alias Orbital.Foundation.Vector3, as: V

  # Clip solid edges before projection. A coplanar plate casts no shadow.
  def front(edges, transform) do
    points =
      Enum.flat_map(edges, fn {a, b} ->
        p = transform.(a)
        q = transform.(b)
        z = elem(p, 2)
        w = elem(q, 2)

        cond do
          z >= 0 and w >= 0 ->
            [p, q]

          z < 0 and w < 0 ->
            []

          true ->
            cut = V.add(p, V.scale(V.subtract(q, p), z / (z - w))) |> put_elem(2, 0.0)
            [cut, if(z >= 0, do: p, else: q)]
        end
      end)

    if Enum.any?(points, &(elem(&1, 2) > 1.0e-12)), do: Enum.uniq(points), else: []
  end

  def project([], _), do: []

  def project(vertices, {u, v, w}) do
    sx = u / w
    sy = v / w
    ps = for({x, y, z} <- vertices, do: {x - z * sx, y - z * sy}) |> Enum.sort() |> Enum.dedup()
    hull = Enum.reverse(tl(chain(Enum.reverse(ps))) ++ tl(chain(ps)))

    if length(hull) < 3 do
      []
    else
      {xs, ys} = Enum.unzip(hull)

      {{Enum.min(xs), Enum.min(ys), Enum.max(xs), Enum.max(ys)},
       Enum.zip(hull, tl(hull) ++ [hd(hull)])}
    end
  end

  defp chain(ps), do: Enum.reduce(ps, [], &push/2)

  defp push(p, [b, a | rest] = xs) do
    if side(a, b, p) <= 0, do: push(p, [a | rest]), else: [p | xs]
  end

  defp push(p, xs), do: [p | xs]
  defp side({x, y}, {u, v}, {a, b}), do: (u - x) * (b - y) - (v - y) * (a - x)
  def area({a, b, c, d}), do: (c - a) * (d - b)
  defp overlap({a, b, c, d}, {{x, y, z, w}, _}), do: a < z and b < w and c > x and d > y
  defp corners({a, b, c, d}), do: [{a, b}, {c, b}, {c, d}, {a, d}]

  def fractions({r, nu, nv, _}, polys) do
    case Enum.filter(polys, &overlap(r, &1)) do
      [] ->
        {1.0, 1.0}

      hits ->
        {a, b, c, d} = r
        dx = (c - a) / nu
        dy = (d - b) / nv

        {sum, low} =
          for i <- 0..(nu - 1), j <- 0..(nv - 1), reduce: {0.0, 1.0} do
            {sum, low} ->
              cell = {a + i * dx, b + j * dy, a + (i + 1) * dx, b + (j + 1) * dy}
              f = lit(cell, Enum.filter(hits, &overlap(cell, &1)))
              {sum + f, min(low, f)}
          end

        {sum / (nu * nv), low}
    end
  end

  def shadowed?(r, polys), do: Enum.any?(polys, fn p -> overlap(r, p) and lit(r, [p]) < 1.0 end)

  # A single silhouette needs only its intersection, not the outside
  # fragments required to subtract a union. Keep winding and arithmetic
  # aligned with the fixed-panel batch.
  defp lit(_, []), do: 1.0

  defp lit(r, [{_, edges} = p]) do
    if overlap(r, p) do
      # Clip large hulls by the four cell sides to keep work linear in hull size.
      rect = corners(r)

      {points, planes} =
        if length(edges) > 12 do
          {Enum.map(edges, &elem(&1, 0)), Enum.zip(rect, tl(rect) ++ [hd(rect)])}
        else
          {rect, edges}
        end

      covered =
        Enum.reduce_while(planes, points, fn {a, b}, points ->
          q = List.last(points)

          {inside, _, _} =
            Enum.reduce(points, {[], q, side(a, b, q)}, fn x, {inside, q, t} ->
              s = side(a, b, x)

              inside =
                if s < 0 != t < 0 do
                  k = t / (t - s)
                  {u, v} = q
                  [{u + k * (elem(x, 0) - u), v + k * (elem(x, 1) - v)} | inside]
                else
                  inside
                end

              {if(s < 0, do: inside, else: [x | inside]), x, s}
            end)

          if length(inside) < 3, do: {:halt, []}, else: {:cont, inside}
        end)

      if covered == [], do: 1.0, else: snap(1.0 - poly_area(covered) / area(r))
    else
      1.0
    end
  end

  defp lit(r, polys) do
    pieces =
      Enum.reduce(polys, [corners(r)], fn {_, edges} = p, parts ->
        if overlap(r, p), do: Enum.flat_map(parts, &subtract(&1, edges, [])), else: parts
      end)

    snap(Enum.sum_by(pieces, &poly_area/1) / area(r))
  end

  defp snap(fraction) do
    cond do
      fraction > 1 - 1.0e-14 -> 1.0
      fraction < 1.0e-14 -> 0.0
      true -> fraction
    end
  end

  defp poly_area([p, q | ps]) do
    {a, _} = Enum.reduce(ps, {0.0, q}, fn r, {s, t} -> {s + side(p, t, r), r} end)
    abs(a) * 0.5
  end

  # Sutherland-Hodgman half-plane clipping. Retain each outside fragment
  # once and pass only the inside polygon on to the next edge.
  defp subtract(_, [], acc), do: acc

  defp subtract(points, [{a, b} | edges], acc) do
    last = List.last(points)

    {inside, outside, _, _} =
      Enum.reduce(points, {[], [], last, side(a, b, last)}, fn p, {ins, out, q, t} ->
        s = side(a, b, p)

        {ins, out} =
          if s < 0 != t < 0 do
            {x, y} = q
            k = t / (t - s)
            cut = {x + k * (elem(p, 0) - x), y + k * (elem(p, 1) - y)}
            {[cut | ins], [cut | out]}
          else
            {ins, out}
          end

        if s < 0, do: {ins, [p | out], p, s}, else: {[p | ins], out, p, s}
      end)

    acc = if length(outside) >= 3, do: [outside | acc], else: acc
    if length(inside) >= 3, do: subtract(inside, edges, acc), else: acc
  end
end
