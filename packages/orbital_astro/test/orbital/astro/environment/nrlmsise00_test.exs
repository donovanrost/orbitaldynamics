defmodule Orbital.Astro.Environment.NRLMSISE00Test do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.NRLMSISE00

  # Original NRL GTD7 driver, with density converted from g/cm³ to kg/m³.
  test "NRL daily Ap cases at the precision of the printed density and temperatures" do
    cases = [
      {[172, 29000, 400, 60, -70, 16, 150, 150, 4], 4.075e-12, 1250.54, 1241.42},
      {[81, 29000, 400, 60, -70, 16, 150, 150, 4], 5.002e-12, 1166.75, 1161.71},
      {[172, 75000, 1000, 60, -70, 16, 150, 150, 4], 2.757e-15, 1239.89, 1239.89},
      {[172, 29000, 100, 60, -70, 16, 150, 150, 4], 3.5840000000000003e-07, 1027.32, 206.89},
      {[172, 29000, 400, 0, -70, 16, 150, 150, 4], 4.81e-12, 1212.4, 1208.14},
      {[172, 29000, 400, 60, 0, 16, 150, 150, 4], 4.356e-12, 1220.15, 1212.71},
      {[172, 29000, 400, 60, -70, 4, 150, 150, 4], 2.4710000000000003e-12, 1116.39, 1113.0},
      {[172, 29000, 400, 60, -70, 16, 70, 150, 4], 1.572e-12, 1031.25, 1024.85},
      {[172, 29000, 400, 60, -70, 16, 150, 180, 4], 4.564e-12, 1306.05, 1293.37},
      {[172, 29000, 400, 60, -70, 16, 150, 150, 40], 4.975e-12, 1361.87, 1347.39},
      {[172, 29000, 0, 60, -70, 16, 150, 150, 4], 1.261, 1027.32, 281.46},
      {[172, 29000, 10, 60, -70, 16, 150, 150, 4], 0.4059, 1027.32, 227.42},
      {[172, 29000, 30, 60, -70, 16, 150, 150, 4], 0.01951, 1027.32, 237.44},
      {[172, 29000, 50, 60, -70, 16, 150, 150, 4], 0.0012950000000000001, 1027.32, 279.56},
      {[172, 29000, 70, 60, -70, 16, 150, 150, 4], 0.0001148, 1027.32, 219.07}
    ]

    for {args, density, exosphere, local} <- cases do
      product = apply(NRLMSISE00, :evaluate, args)
      half_digit = 0.5 * 10 ** (floor(:math.log10(density)) - 3)
      assert_in_delta product.neutral_density_kg_m3, density, half_digit
      assert_in_delta product.temperature_k, local, 0.0051
      assert_in_delta product.exospheric_temperature_k, exosphere, 0.0051
    end
  end

  test "GTS7 includes He and O mixing at equality and disables thermal variation at 300 km" do
    # NRL GTS7 lines 622, 699 and 730 use different strict comparisons.
    density = fn z -> NRLMSISE00.density(172, 29000, z, 60, -70, 16, 150, 150, 4) end

    for {z, left, right} <- [{200, 0.0, -5.7421e-8}, {300, 5.86065e-6, -8.89372e-5}] do
      assert_in_delta density.(z - 1.0e-9) / density.(z) - 1, left, 1.0e-10
      assert_in_delta density.(z + 1.0e-9) / density.(z) - 1, right, 1.0e-10
    end
  end

  test "Cartesian radial probe follows the selected thermal and species branches at cutoffs" do
    alias Orbital.Astro.Environment.MsisAtmosphere
    identity = {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}

    stage = %Orbital.Astro.Environment.Atmosphere.Stage{
      inputs: {172, 29000, {150, 150, 4}, NRLMSISE00},
      to_fixed: identity,
      sun_fixed: {1, 0, 0}
    }

    for cutoff <- [200, 300], shift <- [-0.001, 0.0, 0.001] do
      x = 6378.137 + cutoff + shift
      # Recover the actual representable ellipsoidal height used by the force.
      {_, _, branch} =
        Orbital.Foundation.Ellipsoid.from_cartesian(
          Orbital.Foundation.Ellipsoid.wgs84(),
          {x, 0, 0}
        )

      {:ok, {gx, gy, gz}} = MsisAtmosphere.density_gradient(stage, {x, 0, 0})
      assert is_float(gy) and is_float(gz)
      f = fn h -> NRLMSISE00.density(172, 29000, branch + h, 0, 0, 12, 150, 150, 4, branch) end
      # A forward extrapolation avoids using the force's symmetric stencil.
      direction = if shift <= 0, do: -1, else: 1
      h = direction * 0.0002
      slope = (4 * f.(h / 2) - f.(h) - 3 * f.(0)) / h
      assert_in_delta gx / slope, 1, 2.0e-7
    end
  end

  test "exact position or Sun rotation axis assigns noon local solar time" do
    alias Orbital.Astro.Environment.{Atmosphere.Stage, MsisAtmosphere}
    alias Orbital.Foundation.Ellipsoid

    base = %Stage{
      inputs: {172, 29000, {150, 150, 4}, NRLMSISE00},
      to_fixed: {{1, 0, 0}, {0, 1, 0}, {0, 0, 1}}
    }

    for {r, sun} <- [{{0, 0, 6800}, {1, 0, 0}}, {{0, 6800, 0}, {0, 0, 1}}] do
      {lat, lon, z} = Ellipsoid.from_cartesian(Ellipsoid.wgs84(), r)

      assert MsisAtmosphere.density(%{base | sun_fixed: sun}, r) ==
               NRLMSISE00.density(172, 29000, z, lat, lon, 12, 150, 150, 4)
    end
  end

  test "storm driver and anomalous oxygen mass contribution" do
    storm = {100, 100, 100, 100, 100, 100, 100}

    for {z, rho, t, dt} <- [{400, 5.88e-12, 1409, 0.5}, {100, 2.91e-7, 193.4, 0.05}] do
      product = NRLMSISE00.evaluate(172, 29000, z, 60, -70, 16, 150, 150, storm)
      assert_in_delta product.neutral_density_kg_m3, rho, 0.005 * 10 ** floor(:math.log10(rho))
      assert_in_delta product.temperature_k, t, dt
    end

    product = NRLMSISE00.evaluate(172, 75000, 1000, 60, -70, 16, 150, 150, 4)

    assert_in_delta product.density_kg_m3 - product.neutral_density_kg_m3,
                    2.374e4 * 16 * 1.66e-21,
                    0.0005e4 * 16 * 1.66e-21
  end
end
