defmodule Orbital.Foundation.GnssTimeTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{CalendarTime, Epoch, Glonass, GnssTime, Utc}
  @last 999_999_999_999_999

  test "ICD week origins, nominal offsets and GPS equivalence" do
    for {system, date, utc, offset, gps_week, gps_sow} <- [
          {:galileo, ~D[1999-08-22], "1999-08-21T23:59:47Z", 19, 1024, 0},
          {:beidou, ~D[2006-01-01], "2006-01-01T00:00:00Z", 33, 1356, 14}
        ] do
      {:ok, start} = GnssTime.from_week(system, 0, 0)
      assert start.seconds == Date.diff(date, ~D[2000-01-01]) * 86400 - 43200
      {:ok, civil} = Utc.parse(utc)
      {:ok, tai} = Utc.to_tai(civil)
      assert tai.seconds == start.seconds + offset
      assert Epoch.convert!(start, :tai) == tai
      assert Epoch.convert!(tai, system) == start
      assert GnssTime.week(Epoch.convert!(start, :gps)) == {:ok, {gps_week, gps_sow, 0}}
      assert {:error, _} = GnssTime.week(Epoch.add(start, 0, -1))
    end
  end

  test "full weeks survive each broadcast wrap and ties go to the earlier week" do
    for {scale, bits} <- [gps: 10, gps: 13, galileo: 12, beidou: 13] do
      period = Integer.pow(2, bits)

      for w <- [0, period - 1, period, period + 1, 2 * period], sow <- [0, 604_799] do
        {:ok, e} = GnssTime.from_week(scale, w, sow, @last)
        assert GnssTime.week(e) == {:ok, {w, sow, @last}}
        assert GnssTime.resolve_week(scale, rem(w, period), bits, e) == {:ok, w}

        assert GnssTime.week(Epoch.add(e, 0, 1)) ==
                 {:ok, {w + div(sow + 1, 604_800), rem(sow + 1, 604_800), 0}}
      end

      {:ok, ref} = GnssTime.from_week(scale, div(period, 2), 0)
      assert GnssTime.resolve_week(scale, 0, bits, ref) == {:ok, 0}
      assert GnssTime.resolve_week(scale, 0, bits, Epoch.add(ref, 604_800)) == {:ok, period}
      {:ok, origin} = GnssTime.from_week(scale, 0, 0)

      for {wn, width, r} <- [
            {period - 1, bits, origin},
            {-1, bits, ref},
            {period, bits, ref},
            {0, 11, ref},
            {0, bits, Epoch.new!(0, :tai)}
          ] do
        assert {:error, _} = GnssTime.resolve_week(scale, wn, width, r)
      end
    end
  end

  test "GLONASS ICD example and Gregorian four-year boundaries" do
    for {n4, nt, date} <- [
          {1, 1, ~D[1996-01-01]},
          {2, 839, ~D[2002-04-18]},
          {27, 1460, ~D[2103-12-31]},
          {31, 1461, ~D[2119-12-31]}
        ] do
      tuple = {n4, nt, 0, 0, 0, 1}
      assert {:ok, g} = GnssTime.from_glonass_day(tuple)
      assert GnssTime.glonass_day(g) == {:ok, tuple}
      assert {:ok, e} = Glonass.to_epoch(g)
      assert e.seconds == Date.diff(date, ~D[2000-01-01]) * 86400 - 43200
      assert GnssTime.glonass_day(e) == {:ok, tuple}
      assert GnssTime.resolve_glonass_day(nt, e) == {:ok, {n4, nt}}
    end

    for {n4, nt} <- [{0, 1}, {32, 1}, {1, 0}, {27, 1461}, {1, 1462}] do
      assert {:error, _} = GnssTime.from_glonass_day({n4, nt, 0, 0, 0, 0})
    end

    {:ok, g} = Glonass.new(2000, 1, 1, 0, 0, 0)
    assert GnssTime.resolve_glonass_day(1461, g) == {:ok, {1, 1461}}
    {:ok, g} = Glonass.new(2102, 1, 1, 0, 0, 0)
    assert GnssTime.resolve_glonass_day(1, g) == {:ok, {27, 1}}
    {:ok, g} = Glonass.new(2104, 1, 1, 0, 0, 0)
    assert {:error, _} = GnssTime.resolve_glonass_day(1461, g)
  end

  test "GLONASS civil insertion has its own local date and no count alias" do
    {:ok, a} = Glonass.parse("2017-001T02:59:59.5")
    {:ok, t} = Glonass.to_tai(a)
    assert t == Epoch.new!(536_500_835.5, :tai)

    for {i, label} <- [{0, "02:59:59"}, {1, "02:59:60"}, {2, "03:00:00"}] do
      instant = Epoch.add(t, i)
      {:ok, g} = Glonass.from_tai(instant)
      assert Glonass.add(a, i) == {:ok, g}
      assert Glonass.diff(g, a) == {:ok, {i, 0}}
      assert Glonass.format(g) == {:ok, "2017-01-01T#{label}.500000"}
      assert Glonass.to_tai(g) == {:ok, instant}
      {:ok, u} = Glonass.to_utc(g)
      assert Glonass.from_utc(u) == {:ok, g}
      assert {:ok, tuple} = GnssTime.glonass_day(g)
      assert GnssTime.from_glonass_day(tuple) == {:ok, g}

      if i == 1 do
        assert {6, 367, 2, 59, 60, 500_000_000_000_000} = tuple
        assert {:error, :unrepresentable_utc_leap_second} = Epoch.convert(instant, :glonass)
        assert {:error, :unrepresentable_utc_leap_second} = Glonass.to_epoch(g)
      else
        assert {:ok, e} = Glonass.to_epoch(g)
        assert Epoch.convert!(instant, :glonass) == e
        assert Epoch.convert!(e, :utc).seconds == e.seconds - 10800
        assert Glonass.from_epoch(e) == {:ok, g}
      end
    end

    for {s, expected} <- [{59, "02:59:60"}, {60, "03:00:00"}] do
      {:ok, g} = Glonass.new(2017, 1, 1, 2, 59, s, @last)
      assert Glonass.format(g, precision: 0) == {:ok, "2017-01-01T" <> expected}
    end

    for bad <- ["2016-12-31T23:59:60", "2017-01-02T02:59:60", "2017-01-01T02:59:60Z"] do
      assert {:error, _} = Glonass.parse(bad)
    end

    {:ok, e} = CalendarTime.parse("1965-04-01T03:00:00", :glonass)
    assert Epoch.convert!(e, :tai) == Epoch.convert!(Epoch.convert!(e, :utc), :tai)
  end
end
