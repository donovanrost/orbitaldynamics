defmodule Orbital.Astro.Environment.MoonTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.Environment.{Ephemeris, FixedEnvironment, Moon}
  alias Orbital.Astro.SphericalScene
  alias Orbital.Foundation.{CentralBody, Epoch, Frame, Vector3}

  @orekit Path.expand(
            "../../../../../orbital_evidence/priv/validation/external_truth/orekit_13_1_7_de440/reference.csv",
            __DIR__
          )
  @kernel Path.expand("../../../fixtures/ephemeris/de440s-excerpt.bsp", __DIR__)

  setup_all do
    {:ok, k} = Ephemeris.load(@kernel)

    {:ok, h} =
      Ephemeris.prepare(k, :moon, :earth, {Epoch.new!(820_497_600), Epoch.new!(850_000_000)},
        axes: :eci_j2000,
        outputs: :position
      )

    scene =
      SphericalScene.new!(
        CentralBody.earth(),
        Frame.earth_inertial_j2000(),
        :tdb,
        {FixedEnvironment, nil}
      )

    {:ok, scene: scene, h: h}
  end

  test "topocentric disc against native DE Orekit EME2000 positions", %{h: h} do
    sources = Map.new([:tdb, :utc], &{&1, Moon.new!(h, &1)})

    rows =
      for line <- File.stream!(@orekit),
          [scale, seconds, "Moon", "EME2000", x, y, z | _] <- [String.split(line, ",")] do
        t = String.to_float(seconds)
        moon = sources[if(scale == "UTC", do: :utc, else: :tdb)]

        for {i, j, k} = p <- [{6800, 0, 0}, {0, -42164, 0}, {0, 0, 7200}] do
          [a, b, c] = Enum.map([x, y, z], &elem(Float.parse(&1), 0))
          dx = a - i
          dy = b - j
          dz = c - k
          rho = :math.sqrt(dx * dx + dy * dy)
          az = :math.atan2(dy, dx)
          el = :math.atan2(dz, rho)
          ref = {:math.cos(az) * :math.cos(el), :math.sin(az) * :math.cos(el), :math.sin(el)}
          tangent = :math.sqrt(rho * rho + dz * dz - 1737.4 * 1737.4)
          {:ok, u, alpha} = Moon.disc(moon, t, p)
          assert Vector3.norm(Vector3.subtract(u, ref)) < 1.0e-9
          assert_in_delta alpha, :math.atan2(1737.4, tangent), 1.0e-11
        end
      end

    assert length(rows) == 256
  end

  test "closed balls enclose one-second samples throughout the excerpt", %{scene: scene, h: h} do
    moon = SphericalScene.with_moon!(scene, h).moon

    count =
      for a <- 820_497_600..849_999_600//86400,
          {:ok, c, d} <- [Moon.enclosure(moon, a, a + 300)] do
        for t <- a..(a + 300) do
          {:ok, p} = Moon.position_km(moon, t)
          assert Vector3.norm(Vector3.subtract(p, c)) <= d
        end
      end

    assert length(count) > 250
    assert :unknown == Moon.enclosure(moon, h.lo - 1, h.lo)
    assert {:error, _} = Moon.position_km(moon, h.hi + 1)
    {:ok, p} = Moon.position_km(moon, h.lo)
    assert {:error, :spacecraft_inside_moon} = Moon.disc(moon, h.lo, p)

    for bad <- [%{h | axes: :icrf}, %{h | observer: 3}, %{h | target: 10}] do
      assert_raise ArgumentError, fn -> SphericalScene.with_moon!(scene, bad) end
    end

    assert_raise ArgumentError, fn ->
      SphericalScene.with_moon!(%{scene | frame: Frame.earth_fixed()}, h)
    end
  end

  test "record jumps, isolated chain endpoints, and independent velocity polynomials", %{h: h} do
    row = fn mid, x ->
      {mid, 5.0,
       <<2.0::little-float, 0.0::little-float, 0.0::little-float, x::little-float,
         0.0::little-float, 0.0::little-float>>,
       <<0.0::little-float, 0.0::little-float, 0.0::little-float>>}
    end

    grid = {0, 10, 0, {row.(5, 350_000.0), row.(15, 410_000.0)}}
    m = Moon.new!(%{h | lo: 0, hi: 20, pieces: [{0, 20, true, true, [grid]}]}, :tdb)
    assert {:ok, _, d} = Moon.enclosure(m, 0, 9)
    assert d >= 1.8
    assert :unknown == Moon.enclosure(m, 9, 10)
    assert {:ok, _, _} = Moon.enclosure(m, 10, 20)
    endpoint = {0, 10, 0, {row.(5, 400_000.0)}}

    pieces = [
      {0, 5, true, false, [grid]},
      {5, 5, true, true, [endpoint]},
      {5, 20, false, true, [grid]}
    ]

    m = Moon.new!(%{m.source | pieces: pieces}, :tdb)
    assert :unknown == Moon.enclosure(m, 4, 6)
    assert :unknown == Moon.enclosure(m, 4, 5)
    assert {:ok, centre, _} = Moon.enclosure(m, 5, 5)
    assert centre == {400_000.0, 0.0, 0.0}

    # Midnight UTC at the start of 2017 straddles a one-second TAI offset change.
    utc = 536_500_800
    mid = utc + 69
    grid = {mid - 5, 10, 0, {row.(mid, 350_000.0)}}

    m =
      Moon.new!(
        %{h | lo: mid - 5, hi: mid + 5, pieces: [{mid - 5, mid + 5, true, true, [grid]}]},
        :utc
      )

    assert {:ok, _, _} = Moon.enclosure(m, utc - 2, utc - 1)
    assert {:ok, _, _} = Moon.enclosure(m, utc, utc + 1)
    assert :unknown == Moon.enclosure(m, utc - 1, utc)
  end
end
