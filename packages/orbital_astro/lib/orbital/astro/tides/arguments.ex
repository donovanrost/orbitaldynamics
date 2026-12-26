defmodule Orbital.Astro.Tides.Arguments do
  @moduledoc """
  Tidal arguments in radians and radians per second. Inputs are TT and UT1
  seconds from J2000, with optional dUT1/dTT. Angles need not be normalized.

  * `:conventional` uses GMST06 + π and the frame model's Delaunay angles.
  * `:tdfrph` uses UT1 day fraction minus elongation. At the June 2009
    HARDISP example the conventional τ is 20.9 arcseconds smaller at equal
    scales (23.6 with TT−UT1 = 66.184 s).
  * `:step2` uses the Chapter 7 polynomials. Forming τ before adding
    precession to lunar longitude shifts K1 by about 0.13° in 2009,
    or up to 25 micrometres in displacement.

  Derived from IERS Conventions software. See priv/earth_orientation/IERS.md.
  """
  alias Orbital.Astro.EarthOrientation.Model
  @turn 2 * :math.pi()
  @deg :math.pi() / 180
  @century 3_155_760_000

  def at(convention, tt, ut1, speed \\ 1.0)

  def at(:step2, tt, ut1, speed) do
    t = Model.centuries(tt)
    {s, ds} = polynomial(t, [218.31664563, 481_267.88194, -0.0014663889, 0.00000185139])
    {g, dg} = polynomial(t, [280.4606184, 36000.7700536, 0.00038793, -0.0000000258])
    {pr, dpr} = polynomial(t, [0, 1.396971278, 0.000308889, 0.000000021, 0.000000007])

    {h, dh} =
      polynomial(t, [280.46645, 36000.7697489, 0.00030322222, 0.000000020, -0.00000000654])

    {p, dp} =
      polynomial(t, [83.35324312, 4069.01363525, -0.01032172222, -0.0000124991, 0.00000005263])

    {n, dn} =
      polynomial(t, [234.95544499, 1934.13626197, -0.00207561111, -0.00000213944, 0.00000001650])

    {ps, dps} =
      polynomial(t, [282.93734098, 1.71945766667, 0.00045688889, -0.00000001778, -0.00000000334])

    %{
      doodson: {day(ut1) + g - s, s + pr, h, p, n, ps},
      rates: {@turn * speed / 86400 + dg - ds, ds + dpr, dh, dp, dn, dps}
    }
  end

  def at(kind, tt, ut1, speed) when kind in [:conventional, :tdfrph] do
    t = Model.centuries(tt)
    {_, _, f, d, n} = args = Model.fundamental(t)

    {_, _, df, dd, dn} =
      rates =
      Model.lunar_rates(t) |> Tuple.to_list() |> Enum.map(&(&1 / @century)) |> List.to_tuple()

    {theta, rate} =
      case kind do
        :conventional ->
          {Model.gmst06(ut1, tt) + :math.pi(), Model.gmst06_rate(tt, speed)}

        :tdfrph ->
          {day(ut1) + f + n - d, @turn * speed / 86400 + df + dn - dd}
      end

    %{
      doodson: doodson(theta, args),
      rates: doodson(rate, rates),
      delaunay: args,
      delaunay_rates: rates,
      theta: theta,
      theta_rate: rate
    }
  end

  defp day(u), do: @turn * (:math.fmod(u, 86400) / 86400 + 0.5)

  defp doodson(g, {l, lp, f, d, n}) do
    s = f + n
    {g - s, s, s - d, s - l, -n, s - d - lp}
  end

  defp polynomial(t, coeffs) do
    {v, d} = List.foldr(coeffs, {0.0, 0.0}, fn a, {v, d} -> {a + t * v, v + t * d} end)
    {v * @deg, d * @deg / @century}
  end

  @doc "Doodson dot product, also usable with the rate tuple."
  def angle({a, b, c, d, e, f}, {t, s, h, p, n, ps}),
    do: a * t + b * s + c * h + d * p + e * n + f * ps

  @doc "Chapter 6 phase m(θg + π) − Σ Nⱼ Fⱼ."
  def delaunay_angle(%{theta: g, delaunay: {l, lp, f, d, n}}, {m, a, b, c, e, k}),
    do: m * g - (a * l + b * lp + c * f + e * d + k * n)

  @doc "IERS 2018 secular pole in arcseconds. See ILRS ASC, EGU 2018, Pavlis slide 32."
  def secular_pole(tt) do
    y = tt / 31_557_600
    {0.055 + 0.001677 * y, 0.3205 + 0.003460 * y}
  end
end
