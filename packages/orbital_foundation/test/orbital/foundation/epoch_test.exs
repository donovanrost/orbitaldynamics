defmodule Orbital.Foundation.EpochTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.GnssTime
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale}

  test "every ordered scale pair round trips across the supported era" do
    for year <- 1972..2100//4, src <- Epoch.scales(), dst <- Epoch.scales() do
      s = midnight(Date.new!(year, 6, 1)) + 0.125
      original = Epoch.new!(s, src)
      assert Epoch.parse_scale(Atom.to_string(src)) == {:ok, src}
      converted = Epoch.convert!(original, dst, ut1_utc: -0.312)
      assert converted.scale == dst
      actual = Epoch.convert!(converted, src, ut1_utc: -0.312)
      assert_in_delta Epoch.to_seconds(actual), s, 4 * abs(s) * 2.22e-16
    end
  end

  test "TAI and UTC boundaries at every IERS step" do
    source = Application.app_dir(:orbital_foundation, "priv/leap-seconds.list") |> File.read!()

    assert Base.encode16(:crypto.hash(:sha256, source), case: :lower) ==
             LeapSeconds.provenance().sha256

    {:ok, table} = Orbital.Foundation.LeapSecondTable.parse(source, :leap_seconds_list)

    for {s, offset} <- table.rows do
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

    start = midnight(~D[1960-01-01])
    assert {:error, :utc_before_table} = TimeScale.utc_to_tai(start - 1)
    assert {:error, :utc_before_table} = TimeScale.tai_to_utc(start)
    expiry = midnight(LeapSeconds.provenance().expires_on)
    refute LeapSeconds.beyond_table?(expiry - 1)
    assert LeapSeconds.beyond_table?(expiry)
    assert LeapSeconds.tai_minus_utc(expiry + 86400) == 37
  end

  test "GPS full week counts are independent of broadcast rollover" do
    for {day, week} <- [{~D[1980-01-06], 0}, {~D[2019-04-07], 2048}] do
      assert {:ok, epoch} = GnssTime.from_week(:gps, week, 0.25)
      assert GnssTime.week(epoch) == {:ok, {week, 0, 250_000_000_000_000}}
      assert Epoch.to_seconds(epoch) == midnight(day) + 0.25
      assert Epoch.to_seconds(Epoch.convert!(epoch, :tai)) == Epoch.to_seconds(epoch) + 19
    end

    origin = Epoch.convert!(Epoch.new!(midnight(~D[1980-01-06]), :utc), :gps)
    assert GnssTime.week(origin) == {:ok, {0, 0, 0}}
    assert {:error, :invalid_gnss_epoch} = GnssTime.week(Epoch.add(origin, -1))

    for {w, s} <- [{-1, 0}, {1, -1}, {1, 604_800}, {0.5, 0}],
        do: assert({:error, :invalid_gnss_week} == GnssTime.from_week(:gps, w, s))
  end

  test "UT1 requires explicit DUT1 only when changing scales" do
    ut1 = Epoch.new!(-1_000_000_000, :ut1)
    assert {:ok, ^ut1} = Epoch.convert(ut1, :ut1)
    assert {:error, :missing_ut1_utc} = Epoch.convert(ut1, :utc)
    assert {:error, :invalid_conversion_options} = Epoch.convert(ut1, :utc, ut1_utc: nil)
    assert Epoch.to_seconds(Epoch.convert!(ut1, :utc, ut1_utc: 0.25)) == -1_000_000_000.25
    assert_raise ArgumentError, fn -> Epoch.convert!(ut1, :tai) end
    assert {:error, :invalid_time_scale} = Epoch.parse_scale("unknown")
  end

  defp midnight(date), do: Date.diff(date, ~D[2000-01-01]) * 86_400 - 43_200
end
