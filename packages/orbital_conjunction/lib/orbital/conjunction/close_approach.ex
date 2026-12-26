defmodule Orbital.Conjunction.CloseApproach do
  @moduledoc """
  Geometric screening on a common grid. A primary track is a tuple of cubic
  Bézier segments in km. Catalog binaries use object-major little-endian
  Cartesian states (km, km/s) and one status byte per sample (zero is valid).
  Only the interpolants are screened. The closest sphere hit per object is
  retained, with coverage gaps reported independently.
  """
  alias Orbital.Foundation.Vector3, as: V

  def segment({p, v}, {q, w}, h),
    do: {p, V.add(p, V.scale(v, h / 3)), V.subtract(q, V.scale(w, h / 3)), q}

  def prepare(
        %{states: states, status: status, shape: {n, m, 6}, ids: ids, radius_km: radius} = catalog,
        times
      )
      when is_integer(n) and n > 0 and m >= 2 and length(times) == m and length(ids) == n and
             byte_size(states) == 48 * n * m and byte_size(status) == n * m and is_number(radius) and
             radius > 0 do
    breaks = Map.get(catalog, :breaks, %{})
    axes = Map.get(catalog, :ellipsoid_km)
    grid = Enum.zip(times, tl(times))

    if valid_selection?(Map.get(catalog, :selection, %{})) and valid_breaks?(breaks, n, m) and
         Enum.all?(grid, fn {a, b} -> is_number(a) and is_number(b) and b > a end) and
         Enum.all?(ids, &(is_binary(&1) and &1 != "")) and Enum.uniq(ids) == ids and
         (is_nil(axes) or
            (V.valid?(axes) and Enum.all?(Tuple.to_list(axes), &(&1 > 0 and &1 <= radius)))) do
      {:ok,
       %{
         selection: Map.get(catalog, :selection),
         breaks: breaks,
         states: states,
         status: status,
         ids: ids,
         m: m,
         grid: List.to_tuple(grid),
         radius: radius,
         axes: axes
       }}
    else
      {:error, :invalid_catalog}
    end
  end

  def prepare(_, _), do: {:error, :invalid_catalog}

  defp valid_selection?(selection) do
    is_map(selection) and
      Enum.all?(selection, fn {k, v} ->
        is_binary(k) and is_binary(v) and String.valid?(k) and String.valid?(v)
      end)
  end

  defp valid_breaks?(breaks, n, m) do
    is_map(breaks) and
      Enum.all?(breaks, fn {i, records} ->
        is_integer(i) and i >= 0 and i < n and valid_records?(records, -1, m)
      end)
  end

  defp valid_records?([], _, _), do: true

  defp valid_records?([{i, complete, pieces} | rest], prev, m)
       when is_integer(i) and i > prev and i < m - 1 and is_boolean(complete) do
    valid_pieces?(pieces, 0, complete) and valid_records?(rest, i, m)
  end

  defp valid_records?(_, _, _), do: false

  # A real gap may round to zero width, so only the forward implication holds.
  defp valid_pieces?([], stop, complete), do: not complete or stop == 1

  defp valid_pieces?([{a, {p, v}, b, {q, w}} | rest], stop, complete)
       when is_number(a) and is_number(b) and stop <= a and a < b and b <= 1 do
    (not complete or a == stop) and V.valid?(p) and V.valid?(v) and V.valid?(q) and
      V.valid?(w) and valid_pieces?(rest, b, complete)
  end

  defp valid_pieces?(_, _, _), do: false

  # The cubic displacement is a convex combination of differences of control
  # points. Pad each nominal interval once for all actual candidate tracks.
  def cull(c, nominal, tracks) do
    bounds =
      for i <- 0..(c.m - 2) do
        p = elem(nominal, i)

        pad =
          Enum.reduce(tracks, 0.0, fn track, acc ->
            Enum.reduce(0..3, acc, fn j, b ->
              max(b, V.norm(V.subtract(elem(elem(track, i), j), elem(p, j))))
            end)
          end)

        {a, b} = elem(c.grid, i)
        {p, (b - a) / 3, c.radius + pad + 1.0e-8}
      end
      |> List.to_tuple()

    workers = min(4, System.schedulers_online())
    indexed = Enum.with_index(c.ids)

    if workers > 1 and length(c.ids) * c.m >= 500_000 do
      %{states: states, status: status, m: m, breaks: breaks} = c

      indexed
      |> Enum.chunk_every(ceil(length(c.ids) / workers))
      |> Stream.map(fn rows ->
        local =
          if map_size(breaks) == 0, do: %{}, else: Map.take(breaks, Enum.map(rows, &elem(&1, 1)))

        {rows, local}
      end)
      |> Task.async_stream(fn {rows, local} -> chunk(rows, states, status, m, bounds, local) end,
        max_concurrency: workers,
        ordered: true,
        timeout: :infinity
      )
      |> Enum.reduce(%{intervals: [], coverage_gaps: []}, fn {:ok, part}, acc ->
        %{
          intervals: acc.intervals ++ part.intervals,
          coverage_gaps: acc.coverage_gaps ++ part.coverage_gaps
        }
      end)
    else
      chunk(indexed, c.states, c.status, c.m, bounds, c.breaks)
    end
  end

  defp chunk(indexed, states, status, m, bounds, breaks) do
    {rows, gaps} =
      Enum.reduce(indexed, {[], []}, fn {id, i}, {acc, gaps} ->
        s = binary_part(states, 48 * i * m, 48 * m)
        flags = binary_part(status, i * m, m)
        {hits, gap} = scan_runs(Map.get(breaks, i, []), s, flags, bounds, 0, id, acc, false)
        {hits, if(gap, do: [id | gaps], else: gaps)}
      end)

    %{intervals: Enum.reverse(rows), coverage_gaps: Enum.reverse(gaps)}
  end

  # Keep the packed scan on each ordinary run, including its two end nodes.
  defp scan_runs([], s, flags, bounds, start, id, acc, gap),
    do: scan(s, flags, bounds, start - 1, id, acc, gap, nil)

  defp scan_runs([{left, complete, pieces} | rest], s, flags, bounds, start, id, acc, gap) do
    n = left + 1 - start
    <<part::binary-size(^n * 48), tail::binary>> = s
    <<codes::binary-size(^n), more::binary>> = flags
    {hits, gap} = scan(part, codes, bounds, start - 1, id, acc, gap or not complete, nil)
    {primary, h, limit} = elem(bounds, left)

    hits =
      Enum.reduce(pieces, hits, fn {a, x, b, y}, kept ->
        obj = segment(x, y, 3 * h * (b - a))
        # Subdivision takes convex combinations of control displacements, preserving the pad.
        p = restrict(primary, a, b)
        if near_piece?(obj, p, limit), do: [{id, {left, a, b}, obj} | kept], else: kept
      end)

    scan_runs(rest, tail, more, bounds, left + 1, id, hits, gap)
  end

  defp near_piece?(obj, p, limit) do
    Enum.all?(0..2, fn k ->
      offsets = for i <- 0..3, do: elem(elem(obj, i), k) - elem(elem(p, i), k)
      Enum.min(offsets) <= limit and Enum.max(offsets) >= -limit
    end)
  end

  defp restrict(curve, a, b) do
    prefix = if b == 1, do: curve, else: elem(split(curve, b), 0)
    if a == 0, do: prefix, else: elem(split(prefix, a / b), 1)
  end

  defp split({p, q, r, s}, t) do
    a = lerp(p, q, t)
    b = lerp(q, r, t)
    c = lerp(r, s, t)
    d = lerp(a, b, t)
    e = lerp(b, c, t)
    f = lerp(d, e, t)
    {{p, a, d, f}, {f, e, c, s}}
  end

  defp lerp(p, q, t), do: V.add(p, V.scale(V.subtract(q, p), t))

  defp scan(<<>>, <<>>, _, _, _, acc, gap, _), do: {acc, gap}

  defp scan(
         <<a::little-float-64, b::little-float-64, c::little-float-64, d::little-float-64,
           e::little-float-64, f::little-float-64, rest::binary>>,
         <<0, flags::binary>>,
         bounds,
         i,
         id,
         acc,
         gap,
         previous
       ) do
    hits =
      case previous do
        nil ->
          acc

        {x, y, z, u, v, w} ->
          {{p, q, r, s}, h, limit} = elem(bounds, i)

          if near(x, u, a, d, h, elem(p, 0), elem(q, 0), elem(r, 0), elem(s, 0), limit) and
               near(y, v, b, e, h, elem(p, 1), elem(q, 1), elem(r, 1), elem(s, 1), limit) and
               near(z, w, c, f, h, elem(p, 2), elem(q, 2), elem(r, 2), elem(s, 2), limit) do
            [{id, i, segment({{x, y, z}, {u, v, w}}, {{a, b, c}, {d, e, f}}, 3 * h)} | acc]
          else
            acc
          end
      end

    scan(rest, flags, bounds, i + 1, id, hits, gap, {a, b, c, d, e, f})
  end

  defp scan(<<_::binary-size(48), rest::binary>>, <<_, flags::binary>>, bounds, i, id, acc, _, _) do
    scan(rest, flags, bounds, i + 1, id, acc, true, nil)
  end

  defp near(x, u, a, d, h, p, q, r, s, l) do
    not ((x - p > l and a - s > l and x + h * u - q > l and a - h * d - r > l) or
           (p - x > l and s - a > l and q - x - h * u > l and r - a + h * d > l))
  end

  def screen(c, track, survivors) do
    hits =
      Enum.reduce(survivors.intervals, %{}, fn {id, span, obj}, acc ->
        {i, start, width, primary} =
          case span do
            {i, a, b} -> {i, a, b - a, restrict(elem(track, i), a, b)}
            i -> {i, 0, 1, elem(track, i)}
          end

        [a, b, d, e] = for j <- 0..3, do: V.subtract(elem(obj, j), elem(primary, j))
        curve = power(a, b, d, e)
        {dist, u, dr} = minimum(curve)

        if dist <= c.radius do
          {t, stop} = elem(c.grid, i)
          time = t + (start + u * width) * (stop - t)
          hit = %{id: id, time_s: time, miss_km: dist, rtn_km: nil, inside_at_tca: nil}
          hit = local(hit, primary, u, dr, c.axes)
          Map.update(acc, id, hit, fn old -> if old.miss_km <= dist, do: old, else: hit end)
        else
          acc
        end
      end)
      |> Map.values()
      |> Enum.sort_by(& &1.id)

    status =
      cond do
        hits != [] -> :conflict
        survivors.coverage_gaps != [] -> :coverage_gap
        true -> :clear
      end

    %{status: status, hits: hits}
  end

  defp local(hit, {a, b, c, d}, u, dr, axes) do
    {p, q, r, s} = power(a, b, c, d)
    x = value({p, q, r, s}, u)
    v = V.add(q, V.scale(V.add(V.scale(r, 2), V.scale(s, 3 * u)), u))
    h = V.cross(x, v)

    if V.norm(h) > 0 do
      radial = V.scale(x, 1 / V.norm(x))
      normal = V.scale(h, 1 / V.norm(h))
      rtn = [V.dot(dr, radial), V.dot(dr, V.cross(normal, radial)), V.dot(dr, normal)]

      inside =
        if axes, do: Enum.sum(Enum.zip_with(rtn, Tuple.to_list(axes), &((&1 / &2) ** 2))) <= 1

      %{hit | rtn_km: rtn, inside_at_tca: inside}
    else
      hit
    end
  end

  defp power(a, b, c, d) do
    x = V.subtract(b, a)
    y = V.subtract(V.subtract(c, b), x)
    {a, V.scale(x, 3), V.scale(y, 3), V.subtract(V.subtract(d, c), V.add(x, V.scale(y, 2)))}
  end

  defp value({a, b, c, d}, u),
    do: V.add(a, V.scale(V.add(b, V.scale(V.add(c, V.scale(d, u)), u)), u))

  # r · r' has degree at most five. Each derivative partitions the polynomial
  # into monotone pieces. Keep partition points too, including tangencies.
  defp minimum({a, b, c, d} = curve) do
    poly = [
      3 * V.dot(d, d),
      5 * V.dot(c, d),
      4 * V.dot(b, d) + 2 * V.dot(c, c),
      3 * (V.dot(a, d) + V.dot(b, c)),
      2 * V.dot(a, c) + V.dot(b, b),
      V.dot(a, b)
    ]

    for u <- [0.0, 1.0 | roots(poly)], reduce: {:infinity, 0, nil} do
      best ->
        dr = value(curve, u)
        min(best, {V.norm(dr), u, dr})
    end
  end

  defp roots([x | xs]) when x == 0, do: roots(xs)

  defp roots([a, b]) do
    if abs(b) < abs(a) and a * b < 0, do: [-b / a], else: []
  end

  defp roots([_, _, _ | _] = p) do
    points = roots(Enum.zip_with(p, (length(p) - 1)..1//-1, &Kernel.*/2))
    edges = [0.0 | points] ++ [1.0]

    extra =
      for {a, b} <- Enum.zip(edges, tl(edges)),
          fa = eval(p, a),
          fa * eval(p, b) < 0,
          do: bisect(p, a, b, fa, 48)

    Enum.sort(points ++ extra)
  end

  defp roots(_), do: []
  defp eval(p, u), do: Enum.reduce(p, 0.0, &(&1 + &2 * u))
  defp bisect(_, a, b, _, 0), do: (a + b) / 2

  defp bisect(p, a, b, fa, n) do
    m = (a + b) / 2
    fm = eval(p, m)
    if fa * fm <= 0, do: bisect(p, a, m, fa, n - 1), else: bisect(p, m, b, fm, n - 1)
  end
end
