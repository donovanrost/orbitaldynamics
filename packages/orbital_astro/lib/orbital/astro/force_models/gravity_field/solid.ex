defmodule Orbital.Astro.ForceModels.GravityField.Solid do
  @moduledoc false
  alias Orbital.Astro.Tides.Arguments
  alias Orbital.Foundation.Vector3

  @dir Path.expand("../../../../../priv/earth_orientation", __DIR__)
  @love_file Path.join(@dir, "love.txt")
  @frequency_file Path.join(@dir, "gravity_frequency.txt")
  @external_resource @love_file
  @external_resource @frequency_file
  @love (for line <- File.stream!(@love_file) do
           [n, m, k, i, plus] = String.split(line)

           {{String.to_integer(n), String.to_integer(m)}, String.to_float(k), String.to_float(i),
            String.to_float(plus)}
         end)
  @frequency (for line <- File.stream!(@frequency_file) do
                [_, _, m | rest] = String.split(line)
                [l, lp, f, d, n, _, _, ip, op] = Enum.drop(rest, 5)

                {List.to_tuple(Enum.map([m, l, lp, f, d, n], &String.to_integer/1)),
                 String.to_float(ip) * 1.0e-12, String.to_float(op) * 1.0e-12}
              end)
  @digest :crypto.hash(:sha256, [File.read!(@love_file), File.read!(@frequency_file)])
          |> Base.encode16(case: :lower)
  def digest, do: @digest
  def permanent, do: 4.4228e-8 * -0.31460 * elem(hd(@love), 1)

  def terms(bodies, radius, mu, offset, args) do
    start = %{{2, 0} => {offset, 0.0}}

    base =
      Enum.reduce(bodies, start, fn {position, gm}, acc ->
        body(position, gm / mu, radius, acc)
      end)

    if args, do: frequency(base, args), else: base
  end

  # Fully normalized Pnm times exp(imλ), written in direction cosines
  # so the longitude never needs to be evaluated at the poles.
  defp body(position, ratio, radius, acc) do
    r = Vector3.norm(position)
    {x, y, z} = Vector3.scale(position, 1 / r)
    q = radius / r
    a = ratio * q * q * q / 5
    b = a * q * 5 / 7
    u = x * x - y * y
    v = 2 * x * y
    t = z * z
    p = a * :math.sqrt(15) * z
    h = a * :math.sqrt(15) / 2
    j = b * :math.sqrt(21 / 8) * (5 * t - 1)
    k = b * :math.sqrt(105) / 2 * z
    l = b * :math.sqrt(35 / 8)

    harmonics = [
      {a * :math.sqrt(5) / 2 * (3 * t - 1), 0.0},
      {p * x, p * y},
      {h * u, h * v},
      {b * :math.sqrt(7) / 2 * z * (5 * t - 3), 0.0},
      {j * x, j * y},
      {k * u, k * v},
      {l * (x * u - y * v), l * (y * u + x * v)}
    ]

    Enum.zip_reduce(@love, harmonics, acc, fn {{n, m} = key, re, im, plus}, {c, s}, map ->
      map = add(map, key, re * c + im * s, re * s - im * c)
      if n == 2, do: add(map, {4, m}, plus * c, plus * s), else: map
    end)
  end

  defp frequency(base, args) do
    # Accumulate in the source order without rebuilding the map for each wave.
    {a, b, c} =
      Enum.reduce(@frequency, {base[{2, 0}], base[{2, 1}], base[{2, 2}]}, fn {ids, ip, op},
                                                                             {a, b, d} ->
        theta = Arguments.delaunay_angle(args, ids)
        c = :math.cos(theta)
        s = :math.sin(theta)

        case elem(ids, 0) do
          0 -> {{elem(a, 0) + (ip * c - op * s), 0.0}, b, d}
          1 -> {a, {elem(b, 0) + (ip * s + op * c), elem(b, 1) + (ip * c - op * s)}, d}
          2 -> {a, b, {elem(d, 0) + ip * c, elem(d, 1) - ip * s}}
        end
      end)

    %{base | {2, 0} => a, {2, 1} => b, {2, 2} => c}
  end

  def add(map, key, c, s), do: Map.update(map, key, {c, s}, fn {x, y} -> {x + c, y + s} end)

  def pole({x, y}), do: {-1.333e-9 * (x + 0.0115 * y), -1.333e-9 * (y - 0.0115 * x)}
  def ocean_pole({x, y}), do: {-2.1778e-10 * (x - 0.01724 * y), -1.7232e-10 * (y - 0.03365 * x)}
end
