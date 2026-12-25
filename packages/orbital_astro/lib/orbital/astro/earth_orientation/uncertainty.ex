defmodule Orbital.Astro.EarthOrientation.Uncertainty do
  @moduledoc false
  alias Orbital.Astro.EarthOrientation.Series

  @common ~w(xp_arcsec yp_arcsec ut1_utc_s lod_s)
  @cip ~w(dx_mas dy_mas)
  @fk5 ~w(dpsi_mas deps_mas)
  @rates ~w(x_rate_arcsec_per_day y_rate_arcsec_per_day)
  # Quality column in Series.columns for each packed field, in storage order.
  @groups {7, 7, 6, 6, 8, 8, 7, 7}
  def quantities, do: @common ++ @cip ++ @fk5
  defp names(%{provenance: %{format: :finals1980}}), do: @common ++ @fk5
  defp names(_), do: @common ++ @cip
  defp fields(s), do: if(s.provenance.format == :eop_c04, do: names(s) ++ @rates, else: names(s))

  def node(s, i),
    do: Map.new(Enum.with_index(fields(s)), fn {name, k} -> {name, sigma(s, i, k)} end)

  defp sigma(%{sigmas: <<>>}, _, _), do: nil

  defp sigma(s, i, k) do
    stride = if s.provenance.format == :eop_c04, do: 8, else: 6
    pos = (i * stride + k) * 8
    <<_::binary-size(^pos), v::float-big-64, _::binary>> = s.sigmas
    if v >= 0, do: v
  end

  defp col(s, k, i), do: elem(elem(s.columns, k), i)
  defp flag(s, k, i), do: col(s, elem(@groups, k), i)
  defp time(s, i), do: Series.tai_day(s, i)

  def inventory(s) do
    Map.new(Enum.with_index(fields(s)), fn {name, k} ->
      {counts, gaps} =
        Enum.reduce(0..(s.last_mjd - s.first_mjd), {%{}, []}, fn i, {counts, gaps} ->
          day = s.first_mjd + i

          if sigma(s, i, k) == nil do
            case gaps do
              [[a, b] | rest] when b == day - 1 -> {counts, [[a, day] | rest]}
              _ -> {counts, [[day, day] | gaps]}
            end
          else
            {Map.update(counts, Atom.to_string(flag(s, k, i)), 1, &(&1 + 1)), gaps}
          end
        end)

      unit = elem({"arcsec", "arcsec", "s", "s", "mas", "mas", "arcsec/day", "arcsec/day"}, k)
      {name, %{"unit" => unit, "published" => counts, "unpublished_mjd" => Enum.reverse(gaps)}}
    end)
  end

  def aggregate(s, spans) do
    last = s.last_mjd - s.first_mjd

    if spans != [] and
         Enum.all?(spans, fn {a, b} -> time(s, 0) <= a and a <= b and b <= time(s, last) end) do
      pieces = Enum.flat_map(Enum.sort(spans), &pieces(s, &1, last))

      {:ok,
       Map.new(Enum.with_index(names(s)), fn {name, k} ->
         initial = %{
           max: nil,
           by_status: %{},
           unavailable: [],
           excluded: %{subdaily: s.subdaily, rates: true, interpolation_truncation: true}
         }

         result =
           Enum.reduce(pieces, initial, fn {i, j, a, b}, acc ->
             case bound(s, k, i, j, a, b) do
               {:missing, reason} ->
                 gap = %{
                   tai_s: [a, b],
                   reason: reason,
                   left_open: i != j and a == time(s, i),
                   right_open: i != j and b == time(s, j)
                 }

                 %{acc | unavailable: add_gap(acc.unavailable, gap)}

               {status, value, t} ->
                 peak = %{sigma: value, tai_s: t}

                 peaks =
                   Map.update(acc.by_status, status, peak, fn prev ->
                     if value > prev.sigma, do: peak, else: prev
                   end)

                 %{acc | by_status: peaks, max: max(acc.max || value, value)}
             end
           end)

         {name, %{result | unavailable: Enum.reverse(result.unavailable)}}
       end)}
    else
      {:error, {:outside_coverage, :earth_orientation, {s.first_mjd, s.last_mjd}}}
    end
  end

  defp add_gap([%{reason: r, tai_s: [a, t]} = prev | tail], %{reason: r, tai_s: [t, b]} = gap)
       when not prev.right_open or not gap.left_open,
       do: [%{prev | tai_s: [a, b], right_open: gap.right_open} | tail]

  defp add_gap(gaps, gap), do: [gap | gaps]

  # Nodes are evaluated separately. An open interval may have different
  # quality or a different LOD stencil from either of its limiting nodes.
  defp pieces(s, {a, b}, last) do
    {left, _} = Series.bracket(s, a)
    {right, _} = Series.bracket(s, b)

    Enum.flat_map(left..right, fn i ->
      t = time(s, i)
      node = if a <= t, do: [{i, i, t, t}], else: []

      if i < last and b > t do
        node ++ [{i, i + 1, max(a, t), min(b, time(s, i + 1))}]
      else
        node
      end
    end)
  end

  defp bound(s, 3, i, j, a, b) do
    case Series.lod_stencil(s, i, j) do
      l when is_integer(l) ->
        status = status(s, 2, l, l + 1, false) |> elem(0)

        case {sigma(s, l, 2), sigma(s, l + 1, 2)} do
          {x, y} when is_number(x) and is_number(y) ->
            {status, (x + y) * 86400 / (time(s, l + 1) - time(s, l)), a}

          _ ->
            {:missing, :unpublished_ut1}
        end

      _ ->
        interpolate(s, 3, i, j, a, b)
    end
  end

  defp bound(s, k, i, j, a, b), do: interpolate(s, k, i, j, a, b)

  defp status(s, k, i, j, interior),
    do: Series.stencil(s, elem(@groups, k), i, j, interior)

  defp interpolate(s, k, i, i, t, _) do
    case {flag(s, k, i), sigma(s, i, k)} do
      {:absent, _} -> {:missing, :absent_value}
      {_, nil} -> {:missing, :unpublished}
      {quality, v} -> {quality, v, t}
    end
  end

  defp interpolate(s, k, i, j, a, b) do
    {quality, method} = status(s, k, i, j, k != 3 and i > 0 and j < s.last_mjd - s.first_mjd)
    indices = if method == :cubic, do: (i - 1)..(j + 1), else: i..j
    errors = Enum.map(indices, &sigma(s, &1, k))

    cond do
      quality == :absent ->
        {:missing, :absent_value}

      nil in errors ->
        {:missing, :unpublished}

      true ->
        t = time(s, i)
        h = time(s, j) - t
        {v, f} = peak(s, i, t, h, errors, (a - t) / h, (b - t) / h)
        {quality, v, t + h * f}
    end
  end

  defp peak(_, _, _, _, [x, y], a, b) do
    f = if y > x, do: b, else: a
    {if(x == y, do: x, else: (1 - f) * x + f * y), f}
  end

  # On the central interval the outer cardinal weights are negative.
  # Expand the four signed products in normalized TAI time for the derivative.
  defp peak(s, i, t, h, [w, x, y, z], a, b) do
    u = (time(s, i - 1) - t) / h
    v = (time(s, i + 2) - t) / h

    if w == x and x == y and y == z and u == -1 and v == 2 do
      # The Lebesgue function simplifies exactly on equal, uniform nodes.
      # Avoid rounding a constant published error above an inclusive limit.
      f = min(max(0.5, a), b)
      {x * (1 + f * (1 - f)), f}
    else
      cubic_peak(u, v, w, x, y, z, a, b)
    end
  end

  defp cubic_peak(u, v, w, x, y, z, a, b) do
    terms = [
      {-w / (u * (u - 1) * (u - v)), 0, 1, v},
      {x / (-u * v), u, 1, v},
      {y / ((1 - u) * (1 - v)), u, 0, v},
      {-z / ((v - u) * v * (v - 1)), u, 0, 1}
    ]

    {p, q, r} =
      Enum.reduce(terms, {0.0, 0.0, 0.0}, fn {c, l, m, n}, {p, q, r} ->
        {p + 3 * c, q - 2 * c * (l + m + n), r + c * (l * m + l * n + m * n)}
      end)

    for f <- [a, b | roots(p, q, r)], f >= a and f <= b do
      value =
        cond do
          f == 0 ->
            x

          f == 1 ->
            y

          true ->
            Enum.reduce(terms, 0.0, fn {c, l, m, n}, sum ->
              sum + c * (f - l) * (f - m) * (f - n)
            end)
        end

      {value, f}
    end
    |> Enum.max_by(&elem(&1, 0))
  end

  defp roots(a, b, c) when a == 0, do: if(b == 0, do: [], else: [-c / b])

  defp roots(a, b, c) do
    d = b * b - 4 * a * c

    if d < 0 do
      []
    else
      q = -0.5 * (b + if(b < 0, do: -:math.sqrt(d), else: :math.sqrt(d)))
      if q == 0, do: [0.0], else: [q / a, c / q]
    end
  end
end
