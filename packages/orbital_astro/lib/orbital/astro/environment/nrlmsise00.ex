defmodule Orbital.Astro.Environment.NRLMSISE00 do
  @moduledoc """
  NRLMSISE-00 neutral atmosphere, using the February 2002 parameter set.
  Inputs are UTC day of year and seconds of day, geodetic altitude (km),
  latitude and longitude (degrees), apparent local solar time (hours), centered
  and previous-day observed F10.7 (sfu), and daily Ap or a seven-element Ap tuple.
  Densities are in kg/m³ and both temperatures are in kelvin.

  At 200 km the helium mixing correction still applies. At 300 km the atomic
  oxygen correction still applies, while the lower thermosphere temperature
  variation has already switched off. These choices follow GTS7 lines 699,
  730 and 622 of the NRL distribution, respectively. The density at exactly
  300 km can therefore differ from both one-sided limits.

  Reference: Picone et al. (2002), doi:10.1029/2002JA009430. Equations and
  coefficient data from the NRL distribution:
  https://map.nrl.navy.mil/map/pub/nrl/NRLMSIS/NRLMSISE-00/NRLMSISE-00.FOR
  """

  alias __MODULE__.{Coefficients, Harmonics, TemperatureProfile}
  import :math, only: [exp: 1, log: 1, cos: 1]
  @lower Coefficients.ptm()
  @mix Coefficients.pk1()
  @species Coefficients.pdm()
  @middle Coefficients.pavgm()

  def id, do: "nrlmsise00"
  def atmosphere_driver, do: Orbital.Astro.Environment.MsisAtmosphere

  def evaluate(day, seconds, altitude, latitude, longitude, lst, centered_flux, previous_flux, ap) do
    {density, neutral, local, exosphere} =
      outputs(
        day,
        seconds,
        altitude,
        latitude,
        longitude,
        lst,
        centered_flux,
        previous_flux,
        ap,
        altitude
      )

    %{
      density_kg_m3: density,
      neutral_density_kg_m3: neutral,
      temperature_k: local,
      exospheric_temperature_k: exosphere
    }
  rescue
    ArithmeticError -> {:error, :nonphysical_msis_profile}
  end

  @doc "Effective drag mass density (kg/m³), including anomalous oxygen."
  def density(day, seconds, altitude, latitude, longitude, lst, centered_flux, previous_flux, ap),
    do:
      density(
        day,
        seconds,
        altitude,
        latitude,
        longitude,
        lst,
        centered_flux,
        previous_flux,
        ap,
        altitude
      )

  @doc "Density on the thermal and species-mixing branches selected at nominal_altitude (km)."
  def density(
        day,
        seconds,
        altitude,
        latitude,
        longitude,
        lst,
        centered_flux,
        previous_flux,
        ap,
        nominal_altitude
      ) do
    elem(
      outputs(
        day,
        seconds,
        altitude,
        latitude,
        longitude,
        lst,
        centered_flux,
        previous_flux,
        ap,
        nominal_altitude
      ),
      0
    )
  rescue
    ArithmeticError -> {:error, :nonphysical_msis_profile}
  end

  defp outputs(
         day,
         seconds,
         altitude,
         latitude,
         longitude,
         lst,
         centered_flux,
         previous_flux,
         ap,
         nominal_altitude
       ) do
    ctx =
      Harmonics.prepare(day, seconds, latitude, longitude, lst, centered_flux, previous_flux, ap)

    c = cos(2 * 0.0174533 * latitude)
    gravity = 980.616 * (1 - 0.0026373 * c)
    radius = 2.0e-5 * gravity / (3.085462e-6 + 2.27e-9 * c)
    z = if nominal_altitude >= 72.5, do: altitude, else: 72.5
    branch = max(nominal_altitude, 72.5)
    p = thermal(ctx, branch, gravity, radius)
    h = turbopause(ctx)
    n2 = species(ctx, p, z, branch, 28, 0.0, 2, Coefficients.nitrogen2(), 160, h)

    species =
      for {mass, alpha, i, coeff, limit} <- [
            {4, -0.38, 0, Coefficients.helium(), 200},
            {16, 0.0, 1, Coefficients.oxygen(), 300},
            {32, 0.0, 3, Coefficients.oxygen2(), 250},
            {40, 0.17, 4, Coefficients.argon(), 240},
            {1, -0.38, 5, Coefficients.hydrogen(), 320},
            {14, 0.0, 6, Coefficients.nitrogen(), 450}
          ] do
        {value, bound, _} = species(ctx, p, z, branch, mass, alpha, i, coeff, limit, 1.0)
        corrections(i, z, bound, elem(n2, 1), ctx.dfa) * value
      end

    [he, o, o2, ar, h1, n] = species
    {_, temp} = densu(p, z, 0, 0.0)

    {gas, hot, temp} =
      if nominal_altitude >= 72.5 do
        {4 * he + 16 * o + 28 * elem(n2, 0) + 32 * o2 + 40 * ar + h1 + 14 * n,
         anomalous(ctx, p, z), temp}
      else
        lower(ctx, p, altitude, nominal_altitude, n2, he, o2, ar)
      end

    {1.66e-21 * (gas + 16 * hot), 1.66e-21 * gas, temp, p.tinf}
  end

  defp thermal(ctx, z, gravity, radius) do
    join = mix(16, 2)
    tinf = coefficient(ctx, Coefficients.temperature(), elem(@lower, 0), z > join)
    gradient = coefficient(ctx, Coefficients.gradient(), elem(@lower, 3), z > 72.5)
    {boundary, activity} = Harmonics.upper(ctx, Coefficients.boundary_temperature())
    tlb = elem(@lower, 1) * elem(Coefficients.boundary_temperature(), 0) * (1 + boundary)
    s = gradient / (tinf - tlb)
    base = elem(@lower, 5)
    ta = tinf - (tinf - tlb) * exp(-s * TemperatureProfile.geopotential(join, base, radius))
    dt = (tinf - ta) * s * ((radius + base) / (radius + join)) ** 2

    factors = [
      {110, 6, Coefficients.temp110()},
      {100, 2, Coefficients.temp100()},
      {90, 7, Coefficients.temp90()},
      {72.5, 4, Coefficients.temp72()}
    ]

    nodes =
      for {height, i, coeff} <- factors do
        variation = if z < 300, do: Harmonics.lower(ctx, coeff, activity), else: 0
        {height, elem(@lower, i) * elem(coeff, 0) / (1 - variation)}
      end

    {_, t72} = List.last(nodes)
    var = if z < 300, do: Harmonics.lower(ctx, Coefficients.grad72(), activity), else: 0

    grad72 =
      elem(@lower, 8) * elem(Coefficients.grad72(), 0) * (1 + var) *
        (t72 / (elem(@lower, 4) * elem(Coefficients.temp72(), 0))) ** 2

    %{
      gravity: gravity,
      radius: radius,
      tinf: tinf,
      tlb: tlb,
      s: s,
      join: join,
      base: base,
      profile: TemperatureProfile.prepare([{join, ta} | nodes], dt, grad72, radius),
      nodes: nodes,
      grad72: grad72,
      t72: t72
    }
  end

  defp coefficient(ctx, c, scale, vary) do
    v = if vary, do: elem(Harmonics.upper(ctx, c), 0), else: 0
    scale * elem(c, 0) * (1 + v)
  end

  defp turbopause(ctx),
    do:
      mix(25, 2) *
        (1 +
           mix(25, 1) * ctx.l10 *
             cos(0.0172142 * (ctx.day - elem(Coefficients.temperature(), 13))))

  defp densu(p, z, mass, alpha) do
    zg = TemperatureProfile.geopotential(max(z, p.join), p.base, p.radius)
    t = p.tinf - (p.tinf - p.tlb) * exp(-p.s * zg)
    gamma = mass * p.gravity / ((1 + p.base / p.radius) ** 2 * p.s * 831.4 * p.tinf)
    d = (p.tlb / t) ** (1 + alpha + gamma) * min(50.0, exp(-p.s * gamma * zg))

    if z >= p.join do
      {d, t}
    else
      {tz, f} = TemperatureProfile.evaluate(p.profile, z, mass, p.gravity)
      {d * f * (t / tz) ** alpha, tz}
    end
  end

  defp species(ctx, p, z, branch, mass, alpha, i, coeff, limit, h) do
    base = par(i, 1) * elem(coeff, 0) * exp(elem(Harmonics.upper(ctx, coeff), 0))
    diff = base * elem(densu(p, z, mass, alpha), 0)

    if branch <= limit or mass == 28 do
      xmm = par(2, 5)
      b = base * elem(densu(p, par(i, 3) * h, mass - xmm, alpha - 1), 0)

      if branch <= limit do
        dm = b * elem(densu(p, z, xmm, 0), 0)
        a = par(2, 4) * mix(6, 2) / (xmm - mass)
        y = a * log(dm / diff)

        combined =
          cond do
            y < -10 -> diff
            y > 10 -> dm
            true -> diff * (1 + exp(y)) ** (1 / a)
          end

        {combined, b, dm}
      else
        {diff, b, nil}
      end
    else
      {diff, nil, nil}
    end
  end

  defp corrections(3, z, b, n2, dfa) do
    molecular =
      if b,
        do: ccor(z, log(n2 * par(3, 2) / b), par(3, 6) * mix(8, 2), par(3, 5) * mix(7, 2)),
        else: 1.0

    molecular *
      ccor2(
        z,
        par(3, 4) * mix(24, 2) * (1 + mix(24, 1) * dfa),
        par(3, 8) * mix(23, 2),
        par(3, 7) * mix(22, 2),
        par(3, 8) * mix(23, 1)
      )
  end

  defp corrections(_, _, nil, _, _), do: 1.0

  defp corrections(1, z, _, _, dfa) do
    ccor2(
      z,
      par(1, 2) * mix(17, 2) * (1 + mix(24, 1) * dfa),
      par(1, 6) * mix(4, 2),
      par(1, 5) * mix(3, 2),
      par(1, 6) * mix(5, 2)
    ) *
      ccor(z, par(1, 4) * mix(15, 2), par(1, 8) * mix(14, 2), par(1, 7) * mix(13, 2))
  end

  defp corrections(i, z, b, n2, _) do
    {offset, group, ratio, chem} =
      case i do
        0 ->
          {1, 2, 1.0, 1.0}

        4 ->
          {9, 2, 1.0, 1.0}

        5 ->
          {11, 2, abs(mix(18, 2)),
           ccor(z, par(i, 4) * mix(21, 2), par(i, 8) * mix(20, 2), par(i, 7) * mix(19, 2))}

        6 ->
          {1, 1, abs(mix(3, 1)),
           ccor(z, par(i, 4) * mix(6, 1), par(i, 8) * mix(5, 1), par(i, 7) * mix(4, 1))}
      end

    chem *
      ccor(
        z,
        log(n2 * par(i, 2) * ratio / b),
        par(i, 6) * mix(offset + 1, group),
        par(i, 5) * mix(offset, group)
      )
  end

  defp ccor(z, target, h, center) do
    e = (z - center) / h

    cond do
      e > 70 -> 1.0
      e < -70 -> exp(target)
      true -> exp(target / (1 + exp(e)))
    end
  end

  defp ccor2(z, target, h, center, h2) do
    a = (z - center) / h
    b = (z - center) / h2

    cond do
      max(a, b) > 70 -> 1.0
      max(a, b) < -70 -> exp(target)
      true -> exp(target / (1 + 0.5 * (exp(a) + exp(b))))
    end
  end

  defp anomalous(ctx, p, z) do
    temp = par(7, 10) * mix(7, 1)
    scale = 831.4 * temp * (1 + par(7, 5) / p.radius) ** 2 / (16 * p.gravity)
    base = coefficient_density(ctx, Coefficients.anomalous_oxygen(), par(7, 1))

    hot_profile =
      if z < p.join,
        do: TemperatureProfile.prepare([{p.join, temp} | p.nodes], 0, p.grad72, p.radius),
        else: p.profile

    hot = %{p | tinf: temp, tlb: temp, profile: hot_profile}

    base * elem(densu(hot, z, 16, 0), 0) *
      exp(-par(7, 6) / scale * (exp(-(z - par(7, 5)) / par(7, 6)) - 1))
  end

  defp coefficient_density(ctx, c, scale),
    do: scale * elem(c, 0) * exp(elem(Harmonics.upper(ctx, c), 0))

  defp par(i, j), do: elem(@species, i * 10 + j - 1)
  defp mix(i, j), do: elem(@mix, (j - 1) * 25 + i - 1)

  defp lower(ctx, p, z, branch, {n2, _, mixed}, he, o2, ar) do
    # The final GLOBE7 evaluation at 72.5 km supplies the lower-atmosphere Ap response.
    {_, activity} =
      Harmonics.upper(
        ctx,
        if(branch < 62.5, do: Coefficients.nitrogen2(), else: Coefficients.anomalous_oxygen())
      )

    coeffs = [
      Coefficients.temp55(),
      Coefficients.temp45(),
      Coefficients.temp32(),
      Coefficients.temp20(),
      Coefficients.temp15(),
      Coefficients.temp10(),
      Coefficients.temp0()
    ]

    ts =
      for {c, i} <- Enum.with_index(coeffs),
          do: elem(c, 0) * elem(@middle, i) / (1 - Harmonics.lower(ctx, c, activity))

    [t55, t45, t32, t20, t15, t10, t0] = ts

    gradient = fn c, i, t, nom ->
      elem(c, 0) * elem(@middle, i) * (1 + Harmonics.lower(ctx, c, activity)) * (t / nom) ** 2
    end

    g32 =
      gradient.(Coefficients.grad32(), 8, t32, elem(Coefficients.temp32(), 0) * elem(@middle, 2))

    middle =
      TemperatureProfile.prepare(
        [{72.5, p.t72}, {55, t55}, {45, t45}, {32.5, t32}],
        p.grad72,
        g32,
        p.radius
      )

    {tm, f} =
      TemperatureProfile.evaluate(
        middle,
        if(branch >= 32.5, do: z, else: 32.5),
        par(2, 5),
        p.gravity
      )

    {temp, factor} =
      if branch < 32.5 do
        g0 =
          gradient.(Coefficients.grad0(), 7, t0, elem(Coefficients.temp0(), 0) * elem(@middle, 6))

        low =
          TemperatureProfile.prepare(
            [{32.5, t32}, {20, t20}, {15, t15}, {10, t10}, {0, t0}],
            g32,
            g0,
            p.radius
          )

        {t, k} = TemperatureProfile.evaluate(low, z, par(2, 5), p.gravity)
        {t, f * k}
      else
        {tm, f}
      end

    blend = if branch >= 62.5, do: (z - 62.5) / 10, else: 0
    nitrogen = mixed * factor * (1 + (n2 / mixed - 1) * blend)
    ratio = fn d, i -> par(i, 2) * (1 + (d / (n2 * par(i, 2)) - 1) * blend) end
    {nitrogen * (28 + 4 * ratio.(he, 0) + 32 * ratio.(o2, 3) + 40 * ratio.(ar, 4)), 0, temp}
  end
end
