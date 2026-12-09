defmodule Orbital.Foundation.EpochTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale}

  test "ERFA t_erfa_c.c defining-edge and UT1 vectors, split at JD 2453750.5" do
    vectors = [
      {:tai, :tt, 0.892482639, 0.892855139},
      {:tt, :tai, 0.892482639, 0.892110139},
      {:tai, :utc, 0.892482639, 0.8921006945555555556},
      {:utc, :tai, 0.892100694, 0.8924826384444444444},
      {:tt, :tcg, 0.892482639, 0.8924900312508587113},
      {:tcg, :tt, 0.892862531, 0.8928551387488816828},
      {:tdb, :tcb, 0.892855137, 0.8930195997253656716},
      {:tcb, :tdb, 0.893019599, 0.8928551362746343397},
      {:utc, :ut1, 0.892100694, 0.8921045608981481481},
      {:ut1, :utc, 0.892104561, 0.8921006941018518519},
      {:tai, :ut1, 0.892482639, 0.8921045614537037037},
      {:ut1, :tai, 0.892104561, 0.8924826385462962963}
    ]

    seconds = fn frac -> (2_453_750.5 - 2_451_545) * 86_400 + frac * 86_400 end

    for {src, dst, input, output} <- vectors do
      result = Epoch.convert!(Epoch.new!(seconds.(input), src), dst, ut1_utc: 0.3341)
      assert_in_delta result.seconds_since_j2000, seconds.(output), 1.0e-7
    end
  end

  test "geocentric TDB minus TT against independent daily ERFA samples" do
    # PyERFA 2.0.1.5 / ERFA 2.0.1: dtdb(2451545, s/86400, 0, 0, 0, 0).
    # TT midnight daily, 1972-01-01 through 2100-12-31 inclusive; 47,117 samples.
    # Peak scalar conversion error was 9.290 microseconds, at s=729604800.
    for {s, ref} <- [
          {-883_656_000, -8.232861230585408e-5},
          {-129_600, -1.4260512862988346e-4},
          {844_344_000, -0.0016347320407249656},
          {729_604_800, 0.0010593026515207868},
          {3_187_166_400, -1.274890540451719e-4}
        ] do
      assert_in_delta TimeScale.tt_to_tdb(s) - s, ref, 9.4e-6
    end
  end

  test "every ordered scale pair round trips across the supported era" do
    for year <- 1972..2100//4, src <- Epoch.scales(), dst <- Epoch.scales() do
      s = midnight(Date.new!(year, 6, 1)) + 0.125
      original = Epoch.new!(s, src)
      assert Epoch.parse_scale(Atom.to_string(src)) == {:ok, src}
      converted = Epoch.convert!(original, dst, ut1_utc: -0.312)
      assert converted.scale == dst
      actual = Epoch.convert!(converted, src, ut1_utc: -0.312)
      assert_in_delta actual.seconds_since_j2000, s, 4 * abs(s) * 2.22e-16
    end
  end

  test "TAI and UTC boundaries at every IERS step" do
    source = Application.app_dir(:orbital_foundation, "priv/Leap_Second.dat") |> File.read!()

    assert Base.encode16(:crypto.hash(:sha256, source), case: :lower) ==
             LeapSeconds.provenance().sha256

    for [_, day, month, year, delta] <-
          Regex.scan(~r/^\s*\d+\.0\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)$/m, source) do
      [d, m, y, offset] = Enum.map([day, month, year, delta], &String.to_integer/1)
      s = midnight(Date.new!(y, m, d))
      assert TimeScale.utc_to_tai(s) == s + offset
      assert TimeScale.tai_to_utc(s + offset) == s

      if offset > 10 do
        assert TimeScale.utc_to_tai(s - 0.25) == s + offset - 1.25
        assert TimeScale.tai_to_utc(s + offset - 1.25) == s - 0.25

        for fraction <- [0, 0.5, 0.999] do
          assert {:error, :unrepresentable_utc_leap_second} =
                   TimeScale.tai_to_utc(s + offset - 1 + fraction)
        end
      end
    end

    for {date, delta} <- [{~D[2003-06-01], 32}, {~D[2008-01-17], 33}, {~D[2017-09-01], 37}] do
      assert LeapSeconds.tai_minus_utc(midnight(date)) == delta
    end

    start = midnight(~D[1972-01-01])
    assert {:error, :utc_before_table} = TimeScale.utc_to_tai(start - 1)
    assert {:error, :utc_before_table} = TimeScale.tai_to_utc(start + 9)
    expiry = midnight(LeapSeconds.provenance().expires_on)
    refute LeapSeconds.beyond_table?(expiry - 1)
    assert LeapSeconds.beyond_table?(expiry)
    assert LeapSeconds.tai_minus_utc(expiry + 86400) == 37
  end

  test "GPS full week counts are independent of broadcast rollover" do
    for {day, week} <- [{~D[1980-01-06], 0}, {~D[2019-04-07], 2048}] do
      assert {:ok, epoch} = Epoch.from_gps_week(week, 0.25)
      assert Epoch.gps_week(epoch) == {:ok, {week, 0.25}}
      assert epoch.seconds_since_j2000 == midnight(day) + 0.25
      assert Epoch.convert!(epoch, :tai).seconds_since_j2000 == epoch.seconds_since_j2000 + 19
    end

    origin = Epoch.convert!(Epoch.new!(midnight(~D[1980-01-06]), :utc), :gps)
    assert Epoch.gps_week(origin) == {:ok, {0, 0}}
    assert {:error, :invalid_gps_epoch} = Epoch.gps_week(Epoch.shift(origin, -1))

    for {w, s} <- [{-1, 0}, {1, -1}, {1, 604_800}, {0.5, 0}],
        do: assert({:error, :invalid_gps_week} == Epoch.from_gps_week(w, s))
  end

  test "UT1 requires explicit DUT1 only when changing scales" do
    ut1 = Epoch.new!(-1_000_000_000, :ut1)
    assert {:ok, ^ut1} = Epoch.convert(ut1, :ut1)
    assert {:error, :missing_ut1_utc} = Epoch.convert(ut1, :utc)
    assert {:error, :invalid_conversion_options} = Epoch.convert(ut1, :utc, ut1_utc: nil)
    assert Epoch.convert!(ut1, :utc, ut1_utc: 0.25).seconds_since_j2000 == -1_000_000_000.25
    assert_raise ArgumentError, fn -> Epoch.convert!(ut1, :tai) end
    assert {:error, :invalid_time_scale} = Epoch.parse_scale("unknown")
  end

  defp midnight(date), do: Date.diff(date, ~D[2000-01-01]) * 86_400 - 43_200
end
