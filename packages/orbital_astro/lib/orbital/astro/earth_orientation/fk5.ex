defmodule Orbital.Astro.EarthOrientation.FK5 do
  @moduledoc """
  IAU 1976/1980 angles and analytic rates. Inputs are TT seconds from J2000,
  outputs are radians and radians per second. The 106 coefficients and split
  fundamental arguments follow ERFA nut80 (see priv/earth_orientation/LICENSE).
  """
  alias Orbital.Astro.EarthOrientation.Model
  @as :math.pi() / 648_000
  @century 3_155_760_000
  @unit @as / 10000
  @switch Date.diff(~D[1997-02-27], ~D[2000-01-01]) * 86400 - 43200 + 62.184
  @external_resource Path.expand("../../../../priv/earth_orientation/nut80.txt", __DIR__)
  @terms @external_resource
         |> File.read!()
         |> String.split("\n", trim: true)
         |> Enum.reverse()
         |> Enum.map(fn line ->
           [l, m, f, d, o | coeffs] = String.split(line)

           List.to_tuple(
             Enum.map([l, m, f, d, o], &String.to_integer/1) ++
               Enum.map(coeffs, &String.to_float/1)
           )
         end)
  106 = length(@terms)

  def complementary?(tt), do: tt >= @switch

  defp cubic(t, a, b, c, d) do
    {(a + t * (b + t * (c + t * d))) * @as, (b + t * (2 * c + 3 * d * t)) * @as / @century}
  end

  def precession(tt) do
    t = Model.centuries(tt)

    {cubic(t, 0, 2306.2181, 0.30188, 0.017998), cubic(t, 0, 2004.3109, -0.42665, -0.041833),
     cubic(t, 0, 2306.2181, 1.09468, 0.018203)}
  end

  def obl80(tt), do: cubic(Model.centuries(tt), 84381.448, -46.8150, -0.00059, 0.001813)

  defp argument(t, turns, a, b, c, d) do
    {v, r} = cubic(t, a, b, c, d)
    {v + :math.fmod(turns * t, 1.0) * 2 * :math.pi(), r + turns * 2 * :math.pi() / @century}
  end

  defp lunar_node(t), do: argument(t, -5, 450_160.280, -482_890.539, 7.455, 0.008)

  def nut80(tt) do
    t = Model.centuries(tt)
    {l, dl} = argument(t, 1325, 485_866.733, 715_922.633, 31.310, 0.064)
    {m, dm} = argument(t, 99, 1_287_099.804, 1_292_581.224, -0.577, -0.012)
    {f, df} = argument(t, 1342, 335_778.877, 295_263.137, -13.257, 0.011)
    {d, dd} = argument(t, 1236, 1_072_261.307, 1_105_601.328, -6.891, 0.019)
    {o, do_rate} = lunar_node(t)

    sum(t, l, m, f, d, o, dl, dm, df, dd, do_rate)
  end

  # Unroll in reverse table order, dropping zero argument multipliers.
  # Keep the four accumulators local instead of allocating a tuple per term.
  linear = fn coefficients, names ->
    coefficients
    |> Enum.zip(names)
    |> Enum.reject(fn {n, _} -> n == 0 end)
    |> Enum.map(fn {n, name} -> quote do: unquote(n) * unquote(Macro.var(name, nil)) end)
    |> Enum.reduce(fn term, sum -> quote do: unquote(sum) + unquote(term) end)
  end

  steps =
    for {i, j, k, h, n, a, b, c, e} <- @terms do
      arg = [i, j, k, h, n]
      angle = linear.(arg, [:l, :m, :f, :d, :o])
      rate = linear.(arg, [:dl, :dm, :df, :dd, :do_rate])

      quote do
        angle = unquote(angle)
        rate = unquote(rate)
        sin = :math.sin(angle)
        cos = :math.cos(angle)
        x = unquote(a) + unquote(b) * var!(t)
        y = unquote(c) + unquote(e) * var!(t)
        p = p + x * sin
        q = q + y * cos
        r = r + unquote(b / @century) * sin + x * cos * rate
        s = s + unquote(e / @century) * cos - y * sin * rate
      end
    end

  reduction =
    quote do
      p = q = r = s = 0.0
      unquote_splicing(steps)
      {{p * @unit, r * @unit}, {q * @unit, s * @unit}}
    end

  defp sum(t, l, m, f, d, o, dl, dm, df, dd, do_rate), do: unquote(reduction)

  @doc "Unswitched ERFA equation of the equinoxes, using nominal nutation."
  def eqeq94(tt), do: equinox(tt, elem(nut80(tt), 0), obl80(tt), true)

  def equinox(tt, {psi, dp}, {eps, de}, terms) do
    c = :math.cos(eps)
    value = psi * c
    rate = dp * c - psi * :math.sin(eps) * de

    if terms do
      {o, r} = lunar_node(Model.centuries(tt))

      {value + @as * (0.00264 * :math.sin(o) + 0.000063 * :math.sin(2 * o)),
       rate + @as * r * (0.00264 * :math.cos(o) + 0.000126 * :math.cos(2 * o))}
    else
      {value, rate}
    end
  end
end
