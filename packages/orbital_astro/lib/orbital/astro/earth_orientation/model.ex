defmodule Orbital.Astro.EarthOrientation.Model do
  @moduledoc """
  IAU 2006 precession and IAU 2000A nutation with the P03 adjustments.
  Time arguments named `t` are TT Julian centuries from J2000.0. Angles are radians.
  Series and rotation conventions follow ERFA 2.0.1 (see priv/earth_orientation).
  """
  alias Orbital.Astro.EarthOrientation.{Coefficients, Matrix}
  @as2r :math.pi() / 648_000
  @tau 2 * :math.pi()
  @unit @as2r / 1.0e7

  def centuries(tt_seconds), do: tt_seconds / 3_155_760_000
  defp poly(t, coefficients), do: Enum.reduce(coefficients, 0.0, fn c, sum -> c + t * sum end)

  defp lunar_terms(sun, elongation) do
    [
      [-0.00024470, 0.051635, 31.8792, 1_717_915_923.2178, 485_868.249036],
      [-0.00001149, 0.000136, -0.5532, 129_596_581.0481, sun],
      [0.00000417, -0.001037, -12.7512, 1_739_527_262.8478, 335_779.526232],
      [-0.00003169, 0.006593, -6.3706, 1_602_961_601.2090, elongation],
      [-0.00005939, 0.007702, 7.4722, -6_962_890.5431, 450_160.398036]
    ]
  end

  defp lunar(t, sun, elongation) do
    lunar_terms(sun, elongation)
    |> Enum.map(&(:math.fmod(poly(t, &1), 1_296_000) * @as2r))
    |> List.to_tuple()
  end

  def fundamental(t), do: lunar(t, 1_287_104.793048, 1_072_260.703692)

  # Radians per Julian century. The two ERFA argument sets differ only in constants.
  def lunar_rates(t) do
    lunar_terms(0, 0)
    |> Enum.map(fn [a, b, c, d, _] -> (((4 * a * t + 3 * b) * t + 2 * c) * t + d) * @as2r end)
    |> List.to_tuple()
  end

  defp longitude(t, base, rate), do: :math.fmod(base + rate * t, @tau)
  defp venus(t), do: longitude(t, 3.176146697, 1021.3285546211)
  defp earth(t), do: longitude(t, 1.753470314, 628.3075849991)
  defp precession(t), do: (0.024381750 + 0.00000538691 * t) * t

  @doc "Nutation in longitude and obliquity, in radians, at TT century t."
  def nut06a(t), do: nutation(t, false)

  # Planetary frequencies are constant except for accumulated precession.
  @planetary (for row <- Coefficients.xpl() do
                {nl, nf, nd, nom, nme, nve, nea, nma, nju, nsa, nur, nne, _, _, _, _, _} = row

                frequency =
                  nl * 8328.6914269554 + nf * 8433.466158131 + nd * 7771.3771468121 -
                    nom * 33.757045 + nme * 2608.7903141574 + nve * 1021.3285546211 +
                    nea * 628.3075849991 + nma * 334.0612426700 + nju * 52.9690962641 +
                    nsa * 21.3299104960 + nur * 7.4781598567 + nne * 3.8127774000

                Tuple.insert_at(row, 17, frequency)
              end)

  # Specialize the reductions so position-only series evaluations do no rate work.
  for rates? <- [false, true] do
    defp nutation(t, unquote(rates?)) do
      {dl, dlp, df, dd, dom} = if unquote(rates?), do: lunar_rates(t), else: {0, 0, 0, 0, 0}
      pa_rate = 0.024381750 + 2 * 0.00000538691 * t
      {l, lp, f, d, om} = lunar(t, 1_287_104.79305, 1_072_260.70369)

      {psi_ls, eps_ls, dpls, dels} =
        Enum.reduce(Coefficients.xls(), {0.0, 0.0, 0.0, 0.0}, fn
          {nl, nlp, nf, nd, nom, sp, spt, cp, ce, cet, se}, {psi, eps, dp, de} ->
            a = nl * l + nlp * lp + nf * f + nd * d + nom * om
            s = :math.sin(a)
            c = :math.cos(a)
            ps = sp + spt * t
            ec = ce + cet * t
            vp = psi + ps * s + cp * c
            ve = eps + ec * c + se * s

            if unquote(rates?) do
              da = nl * dl + nlp * dlp + nf * df + nd * dd + nom * dom

              {vp, ve, dp + spt * s + (ps * c - cp * s) * da,
               de + cet * c + (se * c - ec * s) * da}
            else
              {vp, ve, dp, de}
            end
        end)

      l = longitude(t, 2.35555598, 8328.6914269554)
      f = longitude(t, 1.627905234, 8433.466158131)
      d = longitude(t, 5.198466741, 7771.3771468121)
      om = longitude(t, 2.18243920, -33.757045)
      me = longitude(t, 4.402608842, 2608.7903141574)
      ve = venus(t)
      ea = earth(t)
      ma = longitude(t, 6.203480913, 334.0612426700)
      ju = longitude(t, 0.599546497, 52.9690962641)
      sa = longitude(t, 0.874016757, 21.3299104960)
      ur = longitude(t, 5.481293872, 7.4781598567)
      ne = longitude(t, 5.321159000, 3.8127774000)
      pa = precession(t)

      {psi_pl, eps_pl, dppl, depl} =
        Enum.reduce(@planetary, {0.0, 0.0, 0.0, 0.0}, fn
          {nl, nf, nd, nom, nme, nve, nea, nma, nju, nsa, nur, nne, npa, sp, cp, se, ce,
           frequency},
          {psi, eps, dp, de} ->
            a =
              nl * l + nf * f + nd * d + nom * om + nme * me + nve * ve + nea * ea + nma * ma +
                nju * ju + nsa * sa + nur * ur + nne * ne + npa * pa

            s = :math.sin(a)
            c = :math.cos(a)
            vp = psi + sp * s + cp * c
            ve = eps + se * s + ce * c

            if unquote(rates?) do
              da = frequency + npa * pa_rate

              {vp, ve, dp + (sp * c - cp * s) * da, de + (se * c - ce * s) * da}
            else
              {vp, ve, dp, de}
            end
        end)

      j2 = -2.7774e-6 * t
      p = psi_ls + psi_pl
      e = eps_ls + eps_pl
      values = {p * @unit * (1 + 0.4697e-6 + j2), e * @unit * (1 + j2)}

      if unquote(rates?) do
        {values,
         {@unit * ((dpls + dppl) * (1 + 0.4697e-6 + j2) - p * 2.7774e-6),
          @unit * ((dels + depl) * (1 + j2) - e * 2.7774e-6)}}
      else
        values
      end
    end
  end

  @fw [
    [0.0000000260, -0.000002788, -0.00031238, 0.4932044, 10.556378, -0.052928],
    [-0.0000000176, -0.000000440, 0.00053289, 0.0511268, -46.811016, 84381.412819],
    [-0.0000000148, -0.000026452, -0.00018522, 1.5584175, 5038.481484, -0.041775],
    [-0.0000000434, -0.000000576, 0.00200340, -0.0001831, -46.836769, 84381.406]
  ]
  defp fw_rates(t) do
    Enum.map(@fw, fn row ->
      {v, d} = Enum.reduce(row, {0.0, 0.0}, fn a, {v, d} -> {a + t * v, v + t * d} end)
      {@as2r * v, @as2r * d}
    end)
  end

  @doc "Fukushima–Williams bias-precession angles γ̄, φ̄, ψ̄, ε, in radians."
  def pfw06(t), do: angles(t, @fw)
  defp angles(t, terms), do: terms |> Enum.map(&(@as2r * poly(t, &1))) |> List.to_tuple()

  defp fw_matrix({gamma, phi, psi, eps}) do
    Matrix.rx(-eps)
    |> Matrix.multiply(Matrix.rz(-psi))
    |> Matrix.multiply(Matrix.rx(phi))
    |> Matrix.multiply(Matrix.rz(gamma))
  end

  def pmat06(t), do: fw_matrix(pfw06(t))
  def bias, do: pmat06(0)

  def pnm06a(t) do
    {gamma, phi, psi, eps} = pfw06(t)
    {dpsi, deps} = nut06a(t)
    fw_matrix({gamma, phi, psi + dpsi, eps + deps})
  end

  def xy({_, _, {x, y, _}}), do: {x, y}

  def s06(t, x, y), do: elem(locator(t, x, y, 0, 0, false), 0)

  defp locator(t, x, y, dx, dy, rates?) do
    {dl, dlp, df, dd, dom} = if rates?, do: lunar_rates(t), else: {0, 0, 0, 0, 0}
    {l, lp, f, d, om} = lunar(t, 1_287_104.793048, 1_072_260.703692)
    ve = venus(t)
    ea = earth(t)
    pa = precession(t)

    orders = [
      {27.98e-6, Coefficients.s4()},
      {-72574.11e-6, Coefficients.s3()},
      {-122.68e-6, Coefficients.s2()},
      {3808.65e-6, Coefficients.s1()},
      {94.00e-6, Coefficients.s0()}
    ]

    {sum, dsum} =
      Enum.reduce(orders, {15.62e-6, 0.0}, fn {constant, rows}, {acc, dacc} ->
        {w, dw} =
          Enum.reduce(rows, {constant, 0.0}, fn {nl, nlp, nf, nd, nom, nve, nea, npa, s, c},
                                                {w, dw} ->
            a = nl * l + nlp * lp + nf * f + nd * d + nom * om + nve * ve + nea * ea + npa * pa
            si = :math.sin(a)
            co = :math.cos(a)

            derivative =
              if rates? do
                da =
                  nl * dl + nlp * dlp + nf * df + nd * dd + nom * dom + nve * 1021.3285546211 +
                    nea * 628.3075849991 + npa * (0.024381750 + 2 * 0.00000538691 * t)

                dw + (s * co - c * si) * da
              else
                dw
              end

            {w + s * si + c * co, derivative}
          end)

        {w + t * acc, dw + acc + t * dacc}
      end)

    {sum * @as2r - x * y / 2, dsum * @as2r - (x * dy + y * dx) / 2}
  end

  @doc "Nominal X,Y,s and their TT derivatives in radians per second."
  def xys_rates(tt) do
    t = centuries(tt)
    [{g, dg}, {p, dp}, {q, dq}, {e, de}] = fw_rates(t)
    {{psi, eps}, {dpsi, deps}} = nutation(t, true)
    {row1, row2, {x, y, _}} = fw_matrix({g, p, q + psi, e + eps})
    # Compose the four passive rotations. Row 3 of M' is wy row1 − wx row2.
    {a, b, c} = Matrix.rotate(Matrix.rx(p), {0, 0, dg})
    {u, v, w} = Matrix.rotate(Matrix.rz(-q - psi), {a + dp, b, c})
    {i, j, _} = Matrix.rotate(Matrix.rx(-e - eps), {u, v, w - dq - dpsi})

    {dx, dy, _} =
      Orbital.Foundation.Vector3.subtract(
        Orbital.Foundation.Vector3.scale(row1, j),
        Orbital.Foundation.Vector3.scale(row2, i - de - deps)
      )

    {s, ds} = locator(t, x, y, dx, dy, true)
    {{x, y, s}, {centuries(dx), centuries(dy), centuries(ds)}}
  end

  def xys(tt_seconds) do
    t = centuries(tt_seconds)
    {x, y} = xy(pnm06a(t))
    {x, y, s06(t, x, y)}
  end

  @doc "Nominal X,Y,s and equation of origins at TT seconds since J2000."
  def xys_eo(tt_seconds) do
    t = centuries(tt_seconds)
    matrix = pnm06a(t)
    {x, y} = xy(matrix)
    s = s06(t, x, y)
    {{x, y, s}, eors(matrix, s)}
  end

  @doc "Equation of the origins in radians from the equinox matrix and CIO locator."
  def eors({first, second, {x, y, z}}, s) do
    a = x / (1 + z)
    direction = {1 - a * x, -a * y, -x}
    p = Orbital.Foundation.Vector3.dot(first, direction)
    q = Orbital.Foundation.Vector3.dot(second, direction)
    if p == 0 and q == 0, do: s, else: s - :math.atan2(q, p)
  end

  def eo06(tt_seconds), do: elem(xys_eo(tt_seconds), 1)

  defp wrapped(angle) do
    reduced = :math.fmod(angle, @tau)
    if reduced < 0, do: reduced + @tau, else: reduced
  end

  @doc "IAU 1982 GMST in radians, from UT1 seconds since J2000 or UTC seconds and DUT1."
  def gmst82(seconds, offset_s \\ 0) do
    t = (seconds + offset_s) / 3_155_760_000
    fraction_s = :math.fmod(seconds, 86400) + offset_s

    wrapped(
      (fraction_s + poly(t, [-6.2e-6, 0.093104, 8_640_184.812866, 67310.54841])) * (@tau / 86400)
    )
  end

  @doc "GMST82 derivative per UT1 second."
  def gmst82_rate(seconds) do
    t = centuries(seconds)

    (1 + (8_640_184.812866 + t * (2 * 0.093104 - 3 * 6.2e-6 * t)) / 3_155_760_000) *
      (@tau / 86400)
  end

  defp precession_ra(tt_seconds) do
    @as2r *
      poly(centuries(tt_seconds), [
        -0.0000000368,
        -0.000029956,
        -0.00000044,
        1.3915817,
        4612.156534,
        0.014506
      ])
  end

  @doc "IAU 2006 GMST; both arguments are seconds since J2000 in the indicated scales."
  def gmst06(ut1_seconds, tt_seconds), do: wrapped(era(ut1_seconds) + precession_ra(tt_seconds))

  def gmst06_rate(tt_seconds, ut1_speed) do
    t = centuries(tt_seconds)

    @tau * 1.00273781191135448 * ut1_speed / 86400 +
      @as2r *
        poly(t, [-5 * 0.0000000368, -4 * 0.000029956, -3 * 0.00000044, 2 * 1.3915817, 4612.156534]) /
        3_155_760_000
  end

  def gst06(ut1_seconds, tt_seconds), do: wrapped(era(ut1_seconds) - eo06(tt_seconds))

  def ee06(tt_seconds) do
    angle = -eo06(tt_seconds) - precession_ra(tt_seconds)
    angle - @tau * round(angle / @tau)
  end

  # Use a midnight JD and a small day fraction as in SOFA era00. Keeping
  # DUT1 separate preserves its fraction when the caller supplies a UTC epoch.
  def era(seconds, offset_s \\ 0) do
    day = floor(seconds / 86400)
    fraction = (seconds - day * 86400 + offset_s) / 86400 + 0.5
    days = day - 0.5 + fraction

    angle =
      :math.fmod(
        @tau * (0.5 + :math.fmod(fraction, 1.0) + 0.7790572732640 + 0.00273781191135448 * days),
        @tau
      )

    if angle < 0, do: angle + @tau, else: angle
  end

  def sp(t), do: -47.0e-6 * @as2r * t

  # Rx(−yp) Ry(−xp) Rz(s′), omitting products with zeros and ones.
  def polar(xp, yp, sp), do: elem(polar_axes(xp, yp, sp), 0)
  @doc false
  def polar_axes(xp, yp, sp) do
    cx = :math.cos(xp)
    sx = :math.sin(xp)
    cy = :math.cos(yp)
    sy = :math.sin(yp)
    c = :math.cos(sp)
    s = :math.sin(sp)

    {{{cx * c, cx * s, sx}, {sy * sx * c - cy * s, sy * sx * s + cy * c, -sy * cx},
      {-cy * sx * c - sy * s, -cy * sx * s + sy * c, cy * cx}}, cy, sy}
  end

  # Keep timeline.rs in sync. IlluminationBatchTest checks packed states byte for byte.
  def celestial(x, y, s), do: elem(celestial_axes(x, y, s), 0)
  @doc false
  def celestial_axes(x, y, s) do
    z = :math.sqrt(1 - x * x - y * y)
    a = 1 / (1 + z)
    rz = Matrix.rz(-s)

    {Matrix.spin(
       rz,
       {{1 - a * x * x, -a * x * y, -x}, {-a * x * y, 1 - a * y * y, -y},
        {x, y, 1 - a * (x * x + y * y)}}
     ), rz, a, z}
  end
end
