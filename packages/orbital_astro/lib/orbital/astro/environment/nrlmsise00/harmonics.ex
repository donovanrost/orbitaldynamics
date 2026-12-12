defmodule Orbital.Astro.Environment.NRLMSISE00.Harmonics do
  @moduledoc false
  import :math, only: [cos: 1, sin: 1, exp: 1, sqrt: 1]
  @dgtr 0.0174533
  @hr 0.2618
  @dr 0.0172142
  @sr 7.2722e-5

  def prepare(day, sec, lat, long, tloc, f107a, f107, ap) do
    c = sin(lat * @dgtr)
    s = cos(lat * @dgtr)
    c2 = c * c
    c4 = c2 * c2
    s2 = s * s
    l10 = c
    l20 = 0.5 * (3.0 * c2 - 1.0)
    l30 = 0.5 * (5.0 * c * c2 - 3.0 * c)
    l40 = (35.0 * c4 - 30.0 * c2 + 3.0) / 8.0
    l50 = (63.0 * c2 * c2 * c - 70.0 * c2 * c + 15.0 * c) / 8.0
    l60 = (11.0 * c * l50 - 5.0 * l40) / 6.0
    l11 = s
    l21 = 3.0 * c * s
    l31 = 1.5 * (5.0 * c2 - 1.0) * s
    l41 = 2.5 * (7.0 * c2 * c - 3.0 * c) * s
    l51 = 1.875 * (21.0 * c4 - 14.0 * c2 + 1.0) * s
    l61 = (11.0 * c * l51 - 6.0 * l41) / 5.0
    l22 = 3.0 * s2
    l32 = 15.0 * s2 * c
    l42 = 7.5 * (7.0 * c2 - 1.0) * s2
    l52 = 3.0 * c * l42 - 2.0 * l32
    l62 = (11.0 * c * l52 - 7.0 * l42) / 4.0
    l72 = (13.0 * c * l62 - 8.0 * l52) / 5.0
    l33 = 15.0 * s2 * s
    l43 = 105.0 * s2 * s * c
    l53 = (9.0 * c * l43 - 7.0 * l33) / 2.0
    l63 = (11.0 * c * l53 - 8.0 * l43) / 3.0

    %{
      day: day,
      sec: sec,
      lat: lat,
      long: long,
      tloc: tloc,
      df: f107 - f107a,
      dfa: f107a - 150.0,
      ap: ap,
      l10: l10,
      l20: l20,
      l30: l30,
      l40: l40,
      l50: l50,
      l60: l60,
      l11: l11,
      l21: l21,
      l31: l31,
      l41: l41,
      l51: l51,
      l61: l61,
      l22: l22,
      l32: l32,
      l42: l42,
      l52: l52,
      l62: l62,
      l72: l72,
      l33: l33,
      l43: l43,
      l53: l53,
      l63: l63,
      stloc: sin(1 * @hr * tloc),
      ctloc: cos(1 * @hr * tloc),
      s2tloc: sin(2 * @hr * tloc),
      c2tloc: cos(2 * @hr * tloc),
      s3tloc: sin(3 * @hr * tloc),
      c3tloc: cos(3 * @hr * tloc)
    }
  end

  def upper(ctx, p) do
    activity = magnetic_activity(ctx, p)
    {upper_terms(ctx, p, activity), activity}
  end

  defp upper_terms(ctx, p, activity) do
    l10 = ctx.l10
    l20 = ctx.l20
    l30 = ctx.l30
    l40 = ctx.l40
    l50 = ctx.l50
    l60 = ctx.l60
    l11 = ctx.l11
    l21 = ctx.l21
    l31 = ctx.l31
    l41 = ctx.l41
    l51 = ctx.l51
    l61 = ctx.l61
    l22 = ctx.l22
    l32 = ctx.l32
    l42 = ctx.l42
    l52 = ctx.l52
    l72 = ctx.l72
    l33 = ctx.l33
    l43 = ctx.l43
    l63 = ctx.l63
    day = ctx.day
    sec = ctx.sec
    long = ctx.long
    tloc = ctx.tloc
    df = ctx.df
    dfa = ctx.dfa
    stloc = ctx.stloc
    ctloc = ctx.ctloc
    s2tloc = ctx.s2tloc
    c2tloc = ctx.c2tloc
    s3tloc = ctx.s3tloc
    c3tloc = ctx.c3tloc
    cd14 = cos(1 * @dr * (day - elem(p, 13)))
    cd18 = cos(2 * @dr * (day - elem(p, 17)))
    cd32 = cos(1 * @dr * (day - elem(p, 31)))
    cd39 = cos(2 * @dr * (day - elem(p, 38)))

    flux =
      elem(p, 19) * df * (1.0 + elem(p, 59) * dfa) + elem(p, 20) * df * df + elem(p, 21) * dfa +
        elem(p, 29) * dfa ** 2

    f1 = 1.0 + (elem(p, 47) * dfa + elem(p, 19) * df + elem(p, 20) * df * df)
    f2 = 1.0 + (elem(p, 49) * dfa + elem(p, 19) * df + elem(p, 20) * df * df)

    zonal =
      elem(p, 1) * l20 + elem(p, 2) * l40 + elem(p, 22) * l60 + elem(p, 14) * l20 * dfa +
        elem(p, 26) * l10

    annual = elem(p, 18) * cd32
    semiannual = (elem(p, 15) + elem(p, 16) * l20) * cd18
    asymmetric_annual = f1 * (elem(p, 9) * l10 + elem(p, 10) * l30) * cd14
    asymmetric_semiannual = elem(p, 37) * l10 * cd39
    t71 = elem(p, 11) * l21 * cd14
    t72 = elem(p, 12) * l21 * cd14

    diurnal =
      f2 *
        ((elem(p, 3) * l11 + elem(p, 4) * l31 + elem(p, 27) * l51 + t71) * ctloc +
           (elem(p, 6) * l11 + elem(p, 7) * l31 + elem(p, 28) * l51 + t72) * stloc)

    t81 = (elem(p, 23) * l32 + elem(p, 35) * l52) * cd14
    t82 = (elem(p, 33) * l32 + elem(p, 36) * l52) * cd14

    semidiurnal =
      f2 *
        ((elem(p, 5) * l22 + elem(p, 41) * l42 + t81) * c2tloc +
           (elem(p, 8) * l22 + elem(p, 42) * l42 + t82) * s2tloc)

    terdiurnal =
      f2 *
        ((elem(p, 39) * l33 + (elem(p, 93) * l43 + elem(p, 46) * l63) * cd14) * s3tloc +
           (elem(p, 40) * l33 + (elem(p, 94) * l43 + elem(p, 48) * l63) * cd14) * c3tloc)

    daily_magnetic =
      activity *
        (elem(p, 32) + elem(p, 45) * l20 + elem(p, 34) * l40 +
           (elem(p, 100) * l10 + elem(p, 101) * l30 + elem(p, 102) * l50) * cd14 +
           (elem(p, 121) * l11 + elem(p, 122) * l31 + elem(p, 123) * l51) *
             cos(@hr * (tloc - elem(p, 124))))

    storm_magnetic =
      activity *
        (elem(p, 50) + elem(p, 96) * l20 + elem(p, 54) * l40 +
           (elem(p, 125) * l10 + elem(p, 126) * l30 + elem(p, 127) * l50) * cd14 +
           (elem(p, 128) * l11 + elem(p, 129) * l31 + elem(p, 130) * l51) *
             cos(@hr * (tloc - elem(p, 131))))

    longitude =
      (1.0 + elem(p, 80) * dfa) *
        ((elem(p, 64) * l21 + elem(p, 65) * l41 + elem(p, 66) * l61 + elem(p, 103) * l11 +
            elem(p, 104) * l31 + elem(p, 105) * l51 +
            (elem(p, 109) * l11 + elem(p, 110) * l31 + elem(p, 111) * l51) * cd14) *
           cos(@dgtr * long) +
           (elem(p, 90) * l21 + elem(p, 91) * l41 + elem(p, 92) * l61 + elem(p, 106) * l11 +
              elem(p, 107) * l31 + elem(p, 108) * l51 +
              (elem(p, 112) * l11 + elem(p, 113) * l31 + elem(p, 114) * l51) * cd14) *
             sin(@dgtr * long))

    universal_time =
      (1.0 + elem(p, 95) * l10) * (1.0 + elem(p, 81) * dfa) * (1.0 + elem(p, 119) * l10 * cd14) *
        ((elem(p, 68) * l10 + elem(p, 69) * l30 + elem(p, 70) * l50) *
           cos(@sr * (sec - elem(p, 71))))

    universal_time =
      universal_time +
        (elem(p, 76) * l32 + elem(p, 77) * l52 + elem(p, 78) * l72) *
          cos(@sr * (sec - elem(p, 79)) + 2.0 * @dgtr * long) * (1.0 + elem(p, 137) * dfa)

    daily_longitude =
      activity * (1.0 + elem(p, 120) * l10) *
        ((elem(p, 60) * l21 + elem(p, 61) * l41 + elem(p, 62) * l61) *
           cos(@dgtr * (long - elem(p, 63)))) +
        activity * (elem(p, 115) * l11 + elem(p, 116) * l31 + elem(p, 117) * l51) * cd14 *
          cos(@dgtr * (long - elem(p, 118))) +
        activity * (elem(p, 83) * l10 + elem(p, 84) * l30 + elem(p, 85) * l50) *
          cos(@sr * (sec - elem(p, 75)))

    storm_longitude =
      activity * (1.0 + elem(p, 132) * l10) *
        ((elem(p, 52) * l21 + elem(p, 98) * l41 + elem(p, 67) * l61) *
           cos(@dgtr * (long - elem(p, 97)))) +
        activity * (elem(p, 133) * l11 + elem(p, 134) * l31 + elem(p, 135) * l51) * cd14 *
          cos(@dgtr * (long - elem(p, 136))) +
        activity * (elem(p, 55) * l10 + elem(p, 56) * l30 + elem(p, 57) * l50) *
          cos(@sr * (sec - elem(p, 58)))

    magnetic = if is_tuple(ctx.ap), do: storm_magnetic, else: daily_magnetic
    magnetic_longitude = if is_tuple(ctx.ap), do: storm_longitude, else: daily_longitude

    elem(p, 30) + flux + zonal + annual + semiannual + asymmetric_annual + asymmetric_semiannual +
      diurnal + semidiurnal + terdiurnal + magnetic + longitude + universal_time +
      magnetic_longitude
  end

  def lower(ctx, p, activity) do
    l10 = ctx.l10
    l20 = ctx.l20
    l30 = ctx.l30
    l40 = ctx.l40
    l50 = ctx.l50
    l60 = ctx.l60
    l11 = ctx.l11
    l21 = ctx.l21
    l31 = ctx.l31
    l41 = ctx.l41
    l51 = ctx.l51
    l61 = ctx.l61
    l22 = ctx.l22
    l32 = ctx.l32
    l42 = ctx.l42
    l52 = ctx.l52
    l33 = ctx.l33
    day = ctx.day
    long = ctx.long
    dfa = ctx.dfa
    stloc = ctx.stloc
    ctloc = ctx.ctloc
    s2tloc = ctx.s2tloc
    c2tloc = ctx.c2tloc
    s3tloc = ctx.s3tloc
    c3tloc = ctx.c3tloc
    cd14 = cos(1 * @dr * (day - elem(p, 13)))
    cd18 = cos(2 * @dr * (day - elem(p, 17)))
    cd32 = cos(1 * @dr * (day - elem(p, 31)))
    cd39 = cos(2 * @dr * (day - elem(p, 38)))
    flux = elem(p, 21) * dfa

    zonal =
      elem(p, 1) * l20 + elem(p, 2) * l40 + elem(p, 22) * l60 + elem(p, 26) * l10 +
        elem(p, 14) * l30 + elem(p, 59) * l50

    annual = (elem(p, 18) + elem(p, 47) * l20 + elem(p, 29) * l40) * cd32
    semiannual = (elem(p, 15) + elem(p, 16) * l20 + elem(p, 30) * l40) * cd18
    asymmetric_annual = (elem(p, 9) * l10 + elem(p, 10) * l30 + elem(p, 20) * l50) * cd14
    asymmetric_semiannual = elem(p, 37) * l10 * cd39
    t71 = elem(p, 11) * l21 * cd14
    t72 = elem(p, 12) * l21 * cd14

    diurnal =
      (elem(p, 3) * l11 + elem(p, 4) * l31 + t71) * ctloc +
        (elem(p, 6) * l11 + elem(p, 7) * l31 + t72) * stloc

    t81 = (elem(p, 23) * l32 + elem(p, 35) * l52) * cd14
    t82 = (elem(p, 33) * l32 + elem(p, 36) * l52) * cd14

    semidiurnal =
      (elem(p, 5) * l22 + elem(p, 41) * l42 + t81) * c2tloc +
        (elem(p, 8) * l22 + elem(p, 42) * l42 + t82) * s2tloc

    terdiurnal = elem(p, 39) * l33 * s3tloc + elem(p, 40) * l33 * c3tloc
    daily_magnetic = activity * (elem(p, 32) + elem(p, 45) * l20)
    storm_magnetic = elem(p, 50) * activity + elem(p, 96) * l20 * activity

    longitude =
      (1.0 +
         l10 *
           (elem(p, 80) * cos(@dr * (day - elem(p, 81))) +
              elem(p, 85) * cos(2.0 * @dr * (day - elem(p, 86)))) +
         elem(p, 83) * cos(@dr * (day - elem(p, 84))) +
         elem(p, 87) * cos(2.0 * @dr * (day - elem(p, 88)))) *
        ((elem(p, 64) * l21 + elem(p, 65) * l41 + elem(p, 66) * l61 + elem(p, 74) * l11 +
            elem(p, 75) * l31 + elem(p, 76) * l51) * cos(@dgtr * long) +
           (elem(p, 90) * l21 + elem(p, 91) * l41 + elem(p, 92) * l61 + elem(p, 77) * l11 +
              elem(p, 78) * l31 + elem(p, 79) * l51) * sin(@dgtr * long))

    magnetic = if is_tuple(ctx.ap), do: storm_magnetic, else: daily_magnetic

    flux + zonal + annual + semiannual + asymmetric_annual + asymmetric_semiannual + diurnal +
      semidiurnal + terdiurnal + magnetic + longitude
  end

  defp magnetic_activity(%{ap: ap}, p) when is_number(ap) do
    k = elem(p, 43)
    response(ap, if(k < 0, do: 1.0e-5, else: k), elem(p, 44))
  end

  defp magnetic_activity(%{ap: ap, lat: lat}, p) do
    if elem(p, 51) == 0 do
      0.0
    else
      w = min(0.99999, exp(-10800 * abs(elem(p, 51)) / (1 + elem(p, 138) * (45 - abs(lat)))))

      [a, b, c, d, e, f] =
        for i <- 1..6, do: response(elem(ap, i), max(elem(p, 24), 0.0001), elem(p, 25))

      (a + b * w + c * w * w + d * w ** 3 + (e * w ** 4 + f * w ** 12) * (1 - w ** 8) / (1 - w)) /
        (1 + sqrt(w) * (1 - w ** 19) / (1 - w))
    end
  end

  defp response(ap, k, _) when k == 0, do: ap - 4.0

  defp response(ap, k, amplitude) do
    d = ap - 4.0
    d + (amplitude - 1) * (d + (:math.exp(-k * d) - 1) / k)
  end
end
