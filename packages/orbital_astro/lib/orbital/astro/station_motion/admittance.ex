defmodule Orbital.Astro.StationMotion.Admittance do
  @moduledoc false
  # ADMINT at J2000. The spline is linear in admittance, so interpolate
  # unit columns once at compile time and retain only nonzero weights.
  alias Orbital.Astro.Tides.Arguments

  @major [
    {2, 0, 0, 0, 0, 0},
    {2, 2, -2, 0, 0, 0},
    {2, -1, 0, 1, 0, 0},
    {2, 2, 0, 0, 0, 0},
    {1, 1, 0, 0, 0, 0},
    {1, -1, 0, 0, 0, 0},
    {1, 1, -2, 0, 0, 0},
    {1, -2, 0, 1, 0, 0},
    {0, 2, 0, 0, 0, 0},
    {0, 1, 0, -1, 0, 0},
    {0, 0, 2, 0, 0, 0}
  ]

  def weights(path) do
    tides =
      for line <- File.stream!(path) do
        {ids, [h]} = Enum.split(String.split(line), 6)
        {List.to_tuple(Enum.map(ids, &String.to_integer/1)), String.to_float(h)}
      end

    rates = Arguments.at(:tdfrph, 0, 0).rates
    heights = Map.new(tides)

    bands =
      @major
      |> Enum.with_index()
      |> Enum.group_by(fn {k, _} -> elem(k, 0) end, fn {k, i} ->
        {Arguments.angle(k, rates), i, abs(Map.fetch!(heights, k))}
      end)

    for {k, h} <- tides do
      band = elem(k, 0)
      nodes = Enum.sort(bands[band])

      weights =
        for {_, i, base} <- nodes,
            w = spline(nodes, i, Arguments.angle(k, rates)),
            w != 0,
            do: {i, h * w / base}

      {k, (2 - band) * :math.pi() / 2, weights}
    end
  end

  defp spline(nodes, i, x) do
    points = for {f, j, _} <- nodes, do: {f, if(i == j, do: 1.0, else: 0.0)}
    {lo, y} = hd(points)
    {hi, z} = List.last(points)

    cond do
      x <= lo ->
        y

      x >= hi ->
        z

      true ->
        second = curvature(points)

        [{a, u, p}, {b, v, q}] =
          Enum.zip_with(points, second, fn {f, g}, s -> {f, g, s} end)
          |> Enum.chunk_every(2, 1, :discard)
          |> Enum.find(fn [_, {f, _, _}] -> x <= f end)

        r = (x - a) / (b - a)
        l = 1 - r
        l * u + r * v + ((l * l * l - l) * p + (r * r * r - r) * q) * (b - a) * (b - a) / 6
    end
  end

  # HARDISP uses linear interpolation for the three long-period nodes.
  # For four nodes the endpoint slopes come from the adjacent parabolas.
  defp curvature([_, _, _]), do: [0, 0, 0]

  defp curvature([{a, u}, {b, v}, {c, w}, {d, z}]) do
    h = b - a
    k = c - b
    l = d - c
    p = 6 * ((w - v) / k - (v - u) / h)
    q = 6 * ((z - w) / l - (w - v) / k)
    left = p / (h + k)
    right = q / (k + l)
    # Eliminate the endpoint rows of the clamped tridiagonal system.
    aa = 1.5 * h + 2 * k
    bb = 2 * k + 1.5 * l
    f = p - h * left / 2
    g = q - l * right / 2
    m = (f * bb - g * k) / (aa * bb - k * k)
    n = (g - k * m) / bb
    [(left - m) / 2, m, n, (right - n) / 2]
  end
end
