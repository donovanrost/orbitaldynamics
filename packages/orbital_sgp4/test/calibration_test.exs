Code.require_file("../dev/calibration/measure.exs", __DIR__)

defmodule Orbital.Sgp4.CalibrationTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{EarthOrientation.Parameters, FrameTransform}
  alias Orbital.Foundation.Epoch
  alias Orbital.OrbitData.SP3
  alias Calibration.Measure

  test "half-hour grid clips to the period and agrees with signed runtime days" do
    rules = Orbital.Astro.AssumedCovariance.bundled()
    t = 400 * 1800
    assert Measure.slots_for(0, 1000) == 0..336
    assert Measure.slots_for(999 * 1800, 1000) == 663..999
    assert Measure.slots_for(t, 1000) == 64..736
    assert Measure.slots_for(t + 0.001, 1000) == 65..736
    assert Measure.day_bin(64, t) == -7
    assert Measure.day_bin(400, t + 0.001) == -1
    assert Measure.day_bin(400, t) == 1
    assert Measure.day_bin(736, t) == 7

    for epoch <- [t, t + 0.001, t + 1799.999], slot <- Measure.slots_for(epoch, 1000) do
      age = (slot * 1800 - epoch) / 86400
      assert age >= -7 and age <= 7

      assert {:ok, %{day_bin: day}} =
               Orbital.Astro.AssumedCovariance.evaluate(rules, 450, 510, 0.001, 90, age)

      assert day == Measure.day_bin(slot, epoch)
    end
  end

  @tle """
  1 99901U 23001A   24001.50000000  .00000000  00000+0  00000+0 0    18
  2 99901  55.0000  30.0000 0010000  20.0000  10.0000  2.00560000    11
  """
  @truth """
  #dP2024  1  2  0  0 18.00000000       1 ORBIT IGS20 FIT  TST
  ## 2295 172818.00000000   300.00000000 60311     0.000208333
  +    1   G01 00
  %c M  cc GPS
  *  2024  1  2  0  0 18.00000000
  PG01  14767.469564 -18989.679146  11190.327312 999999.999999
  EOF
  """

  test "synthetic GP minus terrestrial truth in the propagated RTN basis" do
    assert {:ok, %{epochs: [{gps, %{"G01" => record}}]}} = SP3.parse(@truth)
    utc = Epoch.convert!(gps, :utc)
    assert gps.seconds - utc.seconds == 18

    {:ok, p} =
      Parameters.new(%{
        ut1_utc_s: 0.16,
        xp_arcsec: 0.17,
        yp_arcsec: -0.22,
        dx_mas: 0.0,
        dy_mas: 0.0,
        lod_s: 0.0
      })

    truth = FrameTransform.position(Measure.rotation(utc, p), record.position_km)

    <<x::little-float-64, y::little-float-64, z::little-float-64, u::little-float-64,
      v::little-float-64, w::little-float-64>> =
      Measure.propagate(Measure.catalog(String.trim(@tle)), [utc])

    # Independent WGS-72 sgp4 2.27 at JD 2460311.5 UTC, ERFA gmst82 with
    # UT1-UTC above and pom00 with s' = 0. Includes SP3 millimetre rounding.
    {r, t, n} = Measure.difference({x, y, z}, {u, v, w}, truth)
    assert_in_delta r, 0.299999862418, 1.0e-6
    assert_in_delta t, -1.199999692795, 1.0e-6
    assert_in_delta n, 0.699999597030, 1.0e-6
  end

  test "published cells exactly match verified, stable bins and the pinned manifest" do
    dir = Path.expand("../dev/calibration", __DIR__)
    stats = File.read!(Path.join(dir, "statistics.json")) |> JSON.decode!()

    digest =
      :crypto.hash(:sha256, File.read!(Path.join(dir, "sha256.txt")))
      |> Base.encode16(case: :lower)

    assert digest == stats["manifest_sha256"]
    rule = Orbital.Astro.AssumedCovariance.bundled().declaration
    [polar | measured] = rule["cells"]
    assert [polar] == JSON.decode!(File.read!(Path.join(dir, "polar.json")))["cells"]

    expected =
      for {id, c} <- stats["cells"], {day, b} <- c["bins"], b["accepted"], into: %{} do
        fit = b["fit"]
        holdout = b["holdout"]
        assert fit["supported"] and holdout["supported"] and fit["stable"]

        for {value, [low, high]} <- Enum.zip(holdout["sigma_rtn_km"], fit["ci95_rtn_km"]),
            do: assert(low <= value and value <= high)

        keys = ~w(sigma_rtn_km ci95_rtn_km n_satellites n_element_sets n_samples)
        {{id, String.to_integer(day)}, Map.take(fit, keys)}
      end

    actual =
      for c <- measured, b <- c["bins"], into: %{} do
        assert c["calibration"]["manifest_sha256"] == digest

        assert Map.take(c, ~w(altitude_km inclination_deg eccentricity)) ==
                 stats["cells"][c["id"]]["envelope"]

        {{c["id"], b["day"]}, Map.delete(b, "day")}
      end

    assert actual == expected
  end
end
