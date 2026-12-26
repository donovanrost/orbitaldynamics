defmodule Orbital.Astro.Environment.Ephemeris.Segment do
  @moduledoc false
  alias Orbital.Astro.Environment.Ephemeris.DAF
  alias Orbital.Astro.EarthOrientation

  def prepare({sign, s}, read, order, lo, hi, axes, outputs) do
    grid(s, read, order, lo, hi, fn mid, radius, x, y, z, v ->
      pos = pack(x, y, z, axes, sign)

      vel =
        case {outputs, v} do
          {:position, _} ->
            <<>>

          {:state, [vx, vy, vz]} ->
            pack(vx, vy, vz, axes, sign)

          {:state, []} ->
            pack(
              derivative(x, radius),
              derivative(y, radius),
              derivative(z, radius),
              axes,
              sign
            )
        end

      {mid, radius, pos, vel}
    end)
  end

  def prepare_time(s, read, order, lo, hi) do
    grid(s, read, order, lo, hi, fn mid, radius, x, y, z, v ->
      {rate, unused} =
        case v do
          [] -> {derivative(x, radius), [y, z]}
          [vx, vy, vz] -> {vx, [y, z, vy, vz]}
        end

      for [a, b] <- Enum.chunk_every(unused, 2) do
        unless Enum.all?(b, &(&1 == 0)) and
                 (s.target == 1_000_000_003 or Enum.all?(a, &(&1 == 0))) do
          DAF.fail({:nonzero_time_padding, s, mid})
        end
      end

      {mid, radius, scalar(x), scalar(rate)}
    end)
  end

  defp scalar(terms), do: for(a <- Enum.reverse(terms), into: <<>>, do: <<a::little-float>>)

  defp grid(s, read, order, lo, hi, pack_record) do
    DAF.check(s.last - s.first >= 4, :segment_length)
    [init, step, size, n] = DAF.floats(read.((s.last - 4) * 8, 32), order)
    components = if s.type == 2, do: 3, else: 6
    width = trunc(size)
    count = trunc(n)

    DAF.check(
      step > 0 and size == width and n == count and count > 0 and width >= 2 + components and
        rem(width - 2, components) == 0 and s.last - s.first + 1 == 4 + width * count,
      :segment_layout
    )

    DAF.check(s.lo >= init and s.hi <= init + step * count, :segment_coverage)
    first = min(floor((lo - init) / step), count - 1)
    last = min(floor((hi - init) / step), count - 1)

    records =
      for i <- first..last do
        [mid, radius | coefficients] =
          DAF.floats(read.((s.first - 1 + i * width) * 8, width * 8), order)

        expected_mid = init + (i + 0.5) * step
        rounding = 4.0e-16 * max(abs(expected_mid), step)

        DAF.check(
          radius > 0 and abs(radius - step / 2) <= rounding and
            abs(mid - expected_mid) <= rounding,
          :record_grid
        )

        [x, y, z | v] = Enum.chunk_every(coefficients, div(width - 2, components))
        pack_record.(mid, radius, x, y, z, v)
      end

    {init, step, first, List.to_tuple(records)}
  end

  # Coefficients already expressed on the requested axes, in ascending order.
  def fitted_record(mid, radius, [x, y, z], outputs) do
    velocity =
      if outputs == :state do
        pack(derivative(x, radius), derivative(y, radius), derivative(z, radius), :icrf, 1)
      else
        <<>>
      end

    {mid, radius, pack(x, y, z, :icrf, 1), velocity}
  end

  # b[k-1] = b[k+1] + 2*k*a[k], with the constant term halved.
  defp derivative([_], _), do: [0.0]

  defp derivative([_ | rest], radius) do
    {_, _, [first | tail]} =
      rest
      |> Enum.with_index(1)
      |> Enum.reverse()
      |> Enum.reduce({0.0, 0.0, []}, fn {a, k}, {b, c, acc} ->
        d = c + 2 * k * a
        {d, b, [d / radius | acc]}
      end)

    [first * 0.5 | tail]
  end

  defp pack(x, y, z, axes, sign) do
    for xyz <- Enum.reverse(Enum.zip([x, y, z])), into: <<>> do
      {a, b, c} =
        case axes do
          :icrf -> xyz
          :eci_j2000 -> EarthOrientation.position(EarthOrientation.frame_bias(), xyz, :forward)
        end

      <<a * sign::little-float, b * sign::little-float, c * sign::little-float>>
    end
  end

  # Terms with the same independent variable can be added coefficient by
  # coefficient. Preserve independent type 3 velocity polynomials.
  def combine(segments) do
    segments
    |> Enum.group_by(fn {init, step, first, records} ->
      {init, step, first, for({mid, radius, _, _} <- Tuple.to_list(records), do: {mid, radius})}
    end)
    |> Enum.sort_by(fn {_, group} -> Enum.find_index(segments, &(&1 == hd(group))) end)
    |> Enum.map(fn {_, group} -> Enum.reduce(group, &combine_grid/2) end)
  end

  defp combine_grid({init, step, first, a}, {_, _, _, b}) do
    rows =
      for i <- 0..(tuple_size(a) - 1) do
        {mid, radius, p, v} = elem(a, i)
        {_, _, q, w} = elem(b, i)
        {mid, radius, add(p, q), add(v, w)}
      end

    {init, step, first, List.to_tuple(rows)}
  end

  defp add(a, b) when byte_size(a) < byte_size(b), do: add(b, a)

  defp add(a, b) do
    {prefix, rest} = :erlang.split_binary(a, byte_size(a) - byte_size(b))
    sum_words(rest, b, prefix)
  end

  defp sum_words(<<>>, <<>>, acc), do: acc

  defp sum_words(<<x::little-float, xs::binary>>, <<y::little-float, ys::binary>>, acc),
    do: sum_words(xs, ys, <<acc::binary, x + y::little-float>>)

  # Differentiate the actual velocity series, including independent type 3
  # coefficients. Build this grid only for callers requesting acceleration.
  def acceleration({init, step, first, records}) do
    rows =
      for {mid, radius, _, v} <- Tuple.to_list(records) do
        triples = for <<a::little-float, b::little-float, c::little-float <- v>>, do: {a, b, c}

        [x, y, z] =
          for i <- 0..2, do: derivative(Enum.map(Enum.reverse(triples), &elem(&1, i)), radius)

        {mid, radius, pack(x, y, z, :icrf, 1), <<>>}
      end

    {init, step, first, List.to_tuple(rows)}
  end

  @compile {:inline, record: 2}
  defp record({init, step, first, records}, t) do
    index = min(floor((t - init) / step) - first, tuple_size(records) - 1)
    elem(records, index)
  end

  def time(grid, t, output) do
    {mid, radius, p, v} = record(grid, t)
    x = (t - mid) / radius
    value = clenshaw(p, x, 2 * x, 0.0, 0.0)
    if output == :value, do: value, else: {value, clenshaw(v, x, 2 * x, 0.0, 0.0)}
  end

  defp clenshaw(<<a::little-float>>, x, _, u, v), do: a + (x * u - v)

  defp clenshaw(<<a::little-float, rest::binary>>, x, xx, u, v),
    do: clenshaw(rest, x, xx, a + xx * u - v, u)

  def evaluate(grid, t, output) do
    {mid, radius, p, v} = record(grid, t)
    x = (t - mid) / radius

    case output do
      :angles -> angles(p, x, 2 * x, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
      :position -> clenshaw(p, x, 2 * x, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
      :velocity -> clenshaw(v, x, 2 * x, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
    end
  end

  defp clenshaw(<<a::little-float, b::little-float, c::little-float>>, x, _, u, v, w, i, j, k),
    do: {a + x * u - i, b + x * v - j, c + x * w - k}

  # The unwrapped prime meridian can exceed ten thousand radians. Add
  # the large constant last to round it only once, as in the PCK evaluator.
  defp angles(<<a::little-float, b::little-float, c::little-float>>, x, _, u, v, w, i, j, k),
    do: {a + (x * u - i), b + (x * v - j), c + (x * w - k)}

  for evaluator <- [:angles, :clenshaw] do
    defp unquote(evaluator)(
           <<a::little-float, b::little-float, c::little-float, rest::binary>>,
           x,
           xx,
           u,
           v,
           w,
           i,
           j,
           k
         ),
         do:
           unquote(evaluator)(
             rest,
             x,
             xx,
             a + xx * u - i,
             b + xx * v - j,
             c + xx * w - k,
             u,
             v,
             w
           )
  end
end
