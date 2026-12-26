defmodule Orbital.Astro.AnalyticMoonTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{Environment, MoonReference}
  alias Orbital.Astro.EarthOrientation.{Matrix, Model}
  alias Environment.{AnalyticMoon, AnalyticSun, Ephemeris, EphemerisProvider, Moon}
  alias Orbital.Foundation.Vector3, as: V
  import MoonReference, only: [window: 2]

  test "ERFA t_moon98 geometric GCRS position in au" do
    p = AnalyticMoon.position((43999.9 - 51544.5) * 86400)
    {x, y, z} = Matrix.rotate(Matrix.transpose(Model.bias()), V.scale(p, 1 / 149_597_870.7))
    assert_in_delta x, -0.2601295959971044180e-2, 1.0e-11
    assert_in_delta y, 0.6139750944302742189e-3, 1.0e-11
    assert_in_delta z, 0.2640794528229828909e-3, 1.0e-11
  end

  test "grid joins, overlapping windows, derived velocity and closed coverage" do
    {a, b} = MoonReference.full()

    for t <- [a - 1, b + 1] do
      error = {:error, {:outside_ephemeris_coverage, 301, 399, t}}
      assert AnalyticMoon.position(t) == error
      assert AnalyticMoon.prepare(window(t, t)) == error
    end

    for start <- [a, -345_600, b - 864_000] do
      stop = start + 864_000
      {:ok, h} = AnalyticMoon.prepare(window(start, stop))
      {:ok, q} = AnalyticMoon.prepare(window(start + 1, stop - 1))

      for t <- start..stop//3600 do
        {p, v} = Ephemeris.state(h, t)
        assert V.norm(V.subtract(p, AnalyticMoon.position(t))) < 0.0001
        assert V.norm(V.subtract(v, MoonReference.velocity(t))) < 1.0e-7
        if t > start and t < stop, do: assert(Ephemeris.state(q, t) == {p, v})
      end

      assert [{:ok, _}, {:error, {:outside_ephemeris_coverage, 301, 399, _}}, {:ok, _}] =
               Ephemeris.batch(h, [stop, start - 1, start])
    end

    assert {:error, :invalid_ephemeris_configuration} =
             AnalyticMoon.prepare(window(0, 1), axes: :icrf)
  end

  test "solar positions and velocities on both sides of annual basis changes" do
    {a, b} = MoonReference.full()
    year = 31_557_600

    for t <- [a - 1, b + 1] do
      assert {:error, {:outside_ephemeris_coverage, 10, 399, t}} ==
               AnalyticSun.prepare(window(t, t))
    end

    for {lo, hi} <- [{a, a + 2 * year}, {-year, year}, {b - 2 * year, b}] do
      {dp, dv} = MoonReference.sun_fit({lo, hi})
      {:ok, h} = AnalyticSun.prepare(window(lo, hi))
      {:ok, q} = AnalyticSun.prepare(window(lo + 1, hi - 1))
      assert dp <= h.provenance["fit_max_m"]
      assert dv <= h.provenance["fit_velocity_max_mm_s"]

      for t <- [lo + 1, lo + year, hi - 1],
          do: assert(Ephemeris.state(h, t) == Ephemeris.state(q, t))

      for t <- [lo - 1, hi + 1],
          do: assert({:error, {:outside_ephemeris_coverage, 10, 399, ^t}} = Ephemeris.state(h, t))
    end
  end

  test "direct and prepared products retain analytic evidence, scene bounds cover the fit" do
    {:ok, d} = AnalyticMoon.fetch(:position, tdb_seconds: 0)
    assert d["position"] == Tuple.to_list(AnalyticMoon.position(0))

    assert {:error, :ephemeris_frame_or_origin_mismatch} =
             AnalyticMoon.fetch(:position, frame: :icrf)

    for mod <- [AnalyticSun, AnalyticMoon] do
      {:ok, h} = mod.prepare(window(-1, 100), outputs: :position)
      {:ok, c} = Environment.configured_provider_capability(EphemerisProvider, prepared: h)
      {:ok, p} = EphemerisProvider.fetch(:position, prepared: h, tdb_seconds: 0)
      assert c["id"] == p["provider_id"]
      assert c["provenance"] == p["provenance"]
      assert c["model"] == h.provenance["model"]
      assert p["provenance"]["kind"] == "analytic"
      assert {:error, :velocity_not_prepared} = Ephemeris.state(h, 0)
    end

    {:ok, h} = AnalyticMoon.prepare(window(-10, 100))
    moon = Moon.new!(h, :tdb)
    assert Moon.describe(moon)["source"]["de440"] == d["provenance"]["de440"]
    assert :unknown = Moon.enclosure(moon, -1, 1)
    assert {:ok, p, r} = Moon.enclosure(moon, 0, 100)
    for t <- 0..100, do: assert(V.norm(V.subtract(p, Ephemeris.position(h, t))) <= r)
    assert {:ok, _, _} = Moon.disc(moon, 2, {7000, 0, 0})
  end

  test "DE440 excerpt, geometric contacts and differential acceleration" do
    {:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
    {rows, _} = MoonReference.compare(k, MoonReference.excerpt())
    expected = [{8.7213, 2.9846}, {10.0068, 2.9555}, {17.6162, 6.2071}, {127.1767, 38.2244}]

    for {{max, rms}, {a, b}} <- Enum.zip(Enum.slice(rows, 4, 4), expected) do
      assert_in_delta max, a, 0.001
      assert_in_delta rms, b, 0.001
    end

    check_limits(rows)

    for {case_name, contacts, acceleration} <- MoonReference.effects(k) do
      assert [0, 0, 1, 1] == Enum.map(contacts, &elem(&1, 0))

      for {_, _, shift} <- contacts,
          do: assert(abs(shift) < %{leo: 1.3, geo: 3.0, lunar: 5.8}[case_name])

      if case_name != :lunar do
        [{absolute, _}, {relative, _}] = acceleration
        assert absolute < 6.0e-13 and relative < 1.0e-4
      end
    end
  end

  if path = System.get_env("DE440_KERNEL") do
    @kernel path
    @tag timeout: 180_000
    test "DE440 half-day grid over the declared life" do
      {:ok, k} = Ephemeris.load(@kernel)
      {rows, _} = MoonReference.compare(k, MoonReference.full())
      check_limits(rows)
    end
  end

  defp check_limits(rows) do
    d = AnalyticMoon.capabilities()["provenance"]["de440"]

    for offset <- [0, 4],
        {key, i} <- Enum.with_index(~w(direction_max_arcsec range_max_km position_max_km)) do
      assert elem(Enum.at(rows, i + offset), 0) <= d[key]
    end

    assert elem(Enum.at(rows, 8), 0) < 0.1
    assert elem(Enum.at(rows, 9), 0) < 0.1
  end
end
