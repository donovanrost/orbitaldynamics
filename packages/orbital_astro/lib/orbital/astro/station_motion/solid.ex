defmodule Orbital.Astro.StationMotion.Solid do
  @moduledoc false
  # Derived from DEHANTTIDEINEL. See priv/earth_orientation/IERS.md.
  alias Orbital.Astro.Tides.Arguments
  alias Orbital.Foundation.Vector3, as: V
  @radius 6_378_136.6
  @sun 332_946.0482
  @moon 0.0123000371

  for {name, order} <- [diu: 1, lon: 0] do
    path = Path.expand("../../../../priv/earth_orientation/step2#{name}.txt", __DIR__)
    @external_resource path
    rows =
      for row <- File.stream!(path) do
        [a, b, c, d, e, r, s, t, u] = String.split(row)

        {List.to_tuple([order | Enum.map([a, b, c, d, e], &String.to_integer/1)]),
         elem(Float.parse(r), 0), elem(Float.parse(s), 0), elem(Float.parse(t), 0),
         elem(Float.parse(u), 0)}
      end

    defp unquote(name)(), do: unquote(Macro.escape(rows))
  end

  def basis({x, y, z} = r) do
    h = :math.sqrt(x * x + y * y)
    norm = V.norm(r)
    {cl, sl} = if h == 0, do: {1.0, 0.0}, else: {x / h, y / h}
    {z / norm, h / norm, cl, sl}
  end

  def cartesian({s, c, cl, sl}, east, north, up) do
    a = c * up - s * north
    {a * cl - sl * east, a * sl + cl * east, s * up + c * north}
  end

  # Body positions in metres. Factor the site longitude out of every
  # diurnal term to share the full Step 2 sum across stations.
  def epoch(sun, moon, tt, ut1) do
    args = Arguments.at(:step2, tt, ut1).doodson

    diurnal =
      Enum.reduce(diu(), {0.0, 0.0, 0.0, 0.0}, fn {k, a, b, c, d}, {r, q, n, e} ->
        theta = Arguments.angle(k, args)
        x = :math.sin(theta)
        y = :math.cos(theta)
        {r + a * x + b * y, q + a * y - b * x, n + c * x + d * y, e + c * y - d * x}
      end)

    long =
      Enum.reduce(lon(), {0.0, 0.0}, fn {k, a, b, c, d}, {r, n} ->
        theta = Arguments.angle(k, args)
        x = :math.sin(theta)
        y = :math.cos(theta)
        {r + a * y + c * x, n + b * y + d * x}
      end)

    {body(sun, @sun), body(moon, @moon), diurnal, long}
  end

  defp body(r, mass) do
    inv = 1 / V.norm(r)
    k = @radius * inv
    {V.scale(r, inv), mass * @radius * k * k * k, k}
  end

  def displacement({s, c, cl, sl} = basis, {sun, moon, {r, q, n, e}, {lr, ln}}) do
    h2 = 0.6078 - 0.0006 * (1 - 1.5 * c * c)
    l2 = 0.0847 + 0.0002 * (1 - 1.5 * c * c)
    tidal = V.add(step1(basis, sun, h2, l2), step1(basis, moon, h2, l2))
    up = 2 * s * c * (r * cl + q * sl) + (3 * s * s - 1) * 0.5 * lr
    north = (c * c - s * s) * (n * cl + e * sl) + 2 * s * c * ln
    east = s * (e * cl - n * sl)
    V.add(tidal, cartesian(basis, east / 1000, north / 1000, up / 1000))
  end

  defp step1({s, c, cl, sl} = basis, {{x, y, z} = unit, fac, k}, h, l) do
    # Components of the body direction in the station meridian.
    a = x * cl + y * sl
    b = x * sl - y * cl
    u = a * c + z * s
    p2 = 3 * (h / 2 - l) * u * u - h / 2
    p3 = 2.5 * (0.292 - 3 * 0.015) * u * u * u + 1.5 * (0.015 - 0.292) * u
    x2 = 3 * l * u
    x3 = 1.5 * 0.015 * (5 * u * u - 1)
    # Out-of-phase diurnal and semidiurnal terms and latitude dependence.
    sin2 = 2 * a * b
    cos2 = a * a - b * b
    t = c * c - s * s
    dr = 3 * 0.0025 * s * c * z * b + 0.75 * 0.0022 * c * c * sin2

    dn =
      3 * 0.0007 * t * z * b - 1.5 * 0.0007 * s * c * sin2 - 3 * 0.0012 * s * s * z * a -
        1.5 * 0.0024 * s * c * cos2

    de =
      3 * 0.0007 * s * z * a + 1.5 * 0.0007 * c * cos2 + 3 * 0.0012 * s * t * z * b -
        1.5 * 0.0024 * s * s * c * sin2

    V.add(
      V.scale(unit, fac * (x2 + k * x3)),
      cartesian(basis, fac * de, fac * dn, fac * (p2 + k * p3 + dr))
    )
  end

  def samples({sun, sv}, {moon, mv}, tt, ut1) do
    {epoch(sun, moon, tt, ut1), epoch(V.add(sun, sv), V.add(moon, mv), tt + 1, ut1 + 1),
     epoch(V.subtract(sun, sv), V.subtract(moon, mv), tt - 1, ut1 - 1)}
  end

  def state(basis, {now, afterwards, before}) do
    {displacement(basis, now),
     V.scale(V.subtract(displacement(basis, afterwards), displacement(basis, before)), 0.5)}
  end
end
