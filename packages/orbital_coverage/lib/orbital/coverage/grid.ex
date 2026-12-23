defmodule Orbital.Coverage.Grid do
  @moduledoc "Equal-area WGS 84 rings or weighted sites in south-to-north, then eastward order."
  alias Orbital.Foundation.{Arguments, Ellipsoid, Vector3}
  @rad :math.pi() / 180
  @earth Ellipsoid.wgs84()
  @e :math.sqrt(@earth.f * (2 - @earth.f))

  def build!(%{"points" => points} = grid) when is_list(points) and points != [] do
    Arguments.fields!(grid, ["points"], "point grid")
    rows = Enum.map(points, &point/1) |> Enum.sort()
    {rows, %{"scheme" => "points", "included_area_km2" => :null}}
  end

  def build!(%{"resolution_deg" => res} = grid) do
    region = Map.get(grid, "region", "global")
    Arguments.fields!(Map.put(grid, "region", region), ~w(resolution_deg region), "grid")
    inside = region!(region)
    n = round(180 / Arguments.number!(res, "resolution_deg", 0.25, 90))
    counts = for i <- 0..(n - 1), do: max(1, round(2 * n * :math.sin(:math.pi() * (i + 0.5) / n)))
    total = Enum.sum(counts)
    area = 2 * :math.pi() * @earth.a_km * @earth.a_km * q(1.0) / total

    {rings, _} =
      Enum.map_reduce(counts, 0, fn count, offset ->
        edge = fn k -> :math.asin(2 * k / total - 1) end
        beta = (edge.(offset) + edge.(offset + count)) / 2
        lat = invert(:math.sin(beta) * q(1.0), -90.0, 90.0, 52)

        ring =
          for j <- 0..(count - 1),
              lon = 360 * (j + 0.5) / count - 180,
              inside.(lat, lon, beta),
              do: {lat, lon, area}

        {ring, offset + count}
      end)

    rows = List.flatten(rings)
    if rows == [], do: raise(ArgumentError, "region contains no grid centres")

    {rows,
     %{
       "scheme" => "authalic_rings",
       "included_area_km2" => area * length(rows),
       "global_count" => total
     }}
  end

  def build!(_), do: raise(ArgumentError, "expected resolution_deg or points")

  defp point([lat, lon]), do: point([lat, lon, 1])

  defp point([lat, lon, w]),
    do:
      {latitude(lat), Arguments.number!(lon, "longitude", -180, 180),
       Arguments.positive!(w, "weight")}

  defp point(_), do: raise(ArgumentError, "expected [latitude, longitude, optional weight]")
  defp latitude(x), do: Arguments.number!(x, "latitude", -90, 90)
  defp q(s), do: (1 - @e * @e) * (s / (1 - @e * @e * s * s) + :math.atanh(@e * s) / @e)
  defp invert(_, a, b, 0), do: (a + b) / 2

  defp invert(v, a, b, n) do
    x = (a + b) / 2
    if q(:math.sin(x * @rad)) < v, do: invert(v, x, b, n - 1), else: invert(v, a, x, n - 1)
  end

  defp region!("global"), do: fn _, _, _ -> true end

  defp region!(%{"band" => [a, b]} = r) when map_size(r) == 1 do
    lo = latitude(a)
    hi = latitude(b)
    fn lat, _, _ -> lat >= lo and lat <= hi end
  end

  defp region!(%{"polygon" => vertices} = r)
       when map_size(r) == 1 and is_list(vertices) and length(vertices) >= 3 do
    # Gnomonic projection preserves short great-circle segments. Reject the
    # opposite hemisphere before doing planar even-odd containment.
    vs =
      for vertex <- vertices do
        unless match?([_, _], vertex), do: raise(ArgumentError, "expected polygon [lat, lon]")
        {lat, lon, _} = point(vertex)
        beta = :math.asin(q(:math.sin(lat * @rad)) / q(1.0))
        Ellipsoid.normal(beta / @rad, lon)
      end

    centre = Arguments.unit!(Enum.reduce(vs, &Vector3.add/2), "polygon centre")
    axis = if abs(elem(centre, 2)) < 0.9, do: {0, 0, 1}, else: {1, 0, 0}
    x = Arguments.unit!(Vector3.cross(axis, centre), "east")
    y = Vector3.cross(centre, x)

    project = fn p ->
      d = Vector3.dot(p, centre)
      if d > 1.0e-12, do: {Vector3.dot(p, x) / d, Vector3.dot(p, y) / d}
    end

    ps = Enum.map(vs, project)

    if nil in ps,
      do: raise(ArgumentError, "polygon must lie in the hemisphere of its mean direction")

    edges = Enum.zip(ps, tl(ps) ++ [hd(ps)])
    validate!(edges)

    fn _, lon, beta ->
      case project.(Ellipsoid.normal(beta / @rad, lon)) do
        nil -> false
        p -> contains?(edges, p, false)
      end
    end
  end

  defp region!(_), do: raise(ArgumentError, "invalid region")

  defp side({a, b}, {c, d}, {x, y}), do: (c - a) * (y - b) - (d - b) * (x - a)

  defp on?({a, b} = p, {c, d} = q, {x, y} = r),
    do: abs(side(p, q, r)) < 1.0e-13 and (x - a) * (x - c) + (y - b) * (y - d) <= 1.0e-13

  defp validate!(edges) do
    indexed = Enum.with_index(edges)
    n = length(edges)

    for {{a, b}, i} <- indexed do
      if a == b, do: raise(ArgumentError, "duplicate polygon vertex")

      for {{c, d}, j} <- indexed, j > i + 1, j - i < n - 1 do
        if on?(a, b, c) or on?(a, b, d) or on?(c, d, a) or on?(c, d, b) or
             (side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0),
           do: raise(ArgumentError, "polygon intersects itself")
      end
    end

    if Enum.all?(edges, fn {a, b} -> abs(side(a, b, elem(hd(edges), 0))) < 1.0e-13 end),
      do: raise(ArgumentError, "degenerate polygon")
  end

  defp contains?([], _, inside), do: inside

  defp contains?([{{a, b} = u, {c, d} = v} | rest], {x, y} = p, inside) do
    cond do
      on?(u, v, p) -> true
      b > y != d > y and x < a + (c - a) * (y - b) / (d - b) -> contains?(rest, p, not inside)
      true -> contains?(rest, p, inside)
    end
  end
end
