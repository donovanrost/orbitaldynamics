defmodule Orbital.Foundation.UtcTest do
  use ExUnit.Case, async: true
  alias Orbital.Foundation.{Epoch, LeapSeconds, TimeScale, Utc}
  @unit 1_000_000_000_000_000
  @base ~D[1858-11-17]
  defp midnight(mjd), do: (mjd - 51544) * 86400 - 43200

  defp pin(delta) do
    bytes =
      File.read!("test/support/Leap_Second.dat")
      |> String.replace("28 June 2027", "1 January 2028")

    bytes = bytes <> "61587.0 1 7 2027 #{37 + delta}\n"

    {:ok, h} =
      LeapSeconds.pin(bytes, :leap_second_dat, Orbital.Artifact.Encoding.sha256_hex(bytes))

    h
  end

  test "GLONASS validates both directions and rounds past a pinned deletion" do
    alias Orbital.Foundation.{Glonass, CalendarTime}
    h = pin(-1)
    assert {:error, :nonexistent_utc} = Glonass.parse("2027-07-01T02:59:59", h)
    {:ok, e} = CalendarTime.parse("2027-07-01T02:59:59", :glonass)
    u = Epoch.convert!(e, :utc)

    for {source, target} <- [{e, :utc}, {u, :glonass}, {e, :tai}] do
      assert {:error, :nonexistent_utc} = Epoch.convert(source, target, leap_seconds: h)
    end

    {:ok, g} = Glonass.parse("2027-07-01T02:59:58.999", h)
    assert Glonass.format(g, precision: 0, leap_seconds: h) == {:ok, "2027-07-01T03:00:00"}
    {:ok, after_step} = Glonass.add(g, 1, 0, h)
    {:ok, tai} = Glonass.to_tai(after_step, h)
    assert Epoch.convert(tai, :glonass, leap_seconds: h) == Glonass.to_epoch(after_step, h)
    assert {:ok, _} = Glonass.parse("2027-07-01T02:59:60", pin(1))
  end

  test "every published insertion preserves the label, exact SI duration and decimal carry" do
    for {s, _, _} <- Enum.drop(LeapSeconds.table().entries, -1) do
      midnight = Epoch.new!(s, :utc)
      {:ok, next} = Utc.from_epoch(midnight)
      {:ok, prior} = Utc.from_epoch(Epoch.add(midnight, -1))
      assert {:ok, {2, 0}} == Utc.diff(next, prior)
      assert {:ok, leap} = Utc.add(prior, 1)
      assert leap.second == 86400
      assert {:ok, ^next} = Utc.add(leap, 1)
      assert {:error, :unrepresentable_utc_leap_second} = Utc.to_epoch(leap)

      for fs <- [0, div(@unit, 2), @unit - 1], style <- [:calendar, :ordinal] do
        u = %{leap | femtoseconds: fs}
        {:ok, text} = Utc.format(u, style: style)
        assert text =~ "T23:59:60."
        assert {:ok, ^u} = Utc.parse(text)
        assert {:ok, t} = Utc.to_tai(u)

        assert Epoch.diff_exact(Epoch.convert!(midnight, :tai), t) ==
                 if(fs == 0, do: {1, 0}, else: {0, @unit - fs})

        assert {:ok, ^u} = Utc.from_tai(t)
      end

      assert Utc.format(%{prior | femtoseconds: @unit - 1}, precision: 6) == Utc.format(leap)
      assert Utc.format(%{leap | femtoseconds: @unit - 1}, precision: 6) == Utc.format(next)
    end
  end

  test "invalid and unannounced labels are never aliases" do
    for text <- ["2016-12-31T22:59:60", "2016-12-30T23:59:60", "2099-12-31T23:59:60"] do
      assert {:error, :invalid_leap_second} = Utc.parse(text)
    end

    assert {:error, :utc_before_table} = Utc.parse("1959-12-31T23:59:59Z")
    assert {:error, :utc_before_table} = Utc.from_tai(Epoch.new!(midnight(36934), :tai))
    assert {:error, :excess_epoch_precision} = Utc.parse("2016-366T23:59:60.0000000000000001Z")
    assert {:ok, u} = Utc.new(2016, 12, 31, 23, 59, 60, 1)
    assert Utc.fields(u) == {2016, 12, 31, 23, 59, 60, 1}
  end

  test "signed extensions skip deleted counts in scalar, split, fixed DUT1 and civil routes" do
    h = pin(-1)
    assert :ok = LeapSeconds.verify(h)
    assert {:ok, _} = Utc.parse("2027-06-30T23:59:60", pin(1))
    assert {:error, :nonexistent_utc} = Utc.parse("2027-06-30T23:59:59.5", h)
    assert {:ok, last} = Utc.parse("2027-06-30T23:59:58.999999999999999", h)
    assert {:ok, first} = Utc.add(last, 0, 1, h)
    assert {:ok, "2027-07-01T00:00:00.000000Z"} = Utc.format(last, precision: 6, leap_seconds: h)
    assert {:ok, {0, 1}} = Utc.diff(first, last, h)
    s = midnight(61587)

    for f <- [0, 0.5, 0.999] do
      e = Epoch.new!(s - 1 + f, :utc)
      assert {:error, :nonexistent_utc} = TimeScale.utc_to_tai(s - 1 + f, h)

      for target <- [:tai, :ut1, :tt] do
        assert {:error, :nonexistent_utc} = Epoch.convert(e, target, leap_seconds: h, ut1_utc: 0)
      end

      assert {:error, :nonexistent_utc} =
               Epoch.convert(%{e | scale: :ut1}, :utc, ut1_utc: 0, leap_seconds: h)

      assert TimeScale.tai_to_utc(s + 35 + f, h) == s - 2 + f
    end

    assert TimeScale.tai_to_utc(s + 36, h) == s
    assert {:ok, ^last} = Utc.from_tai(Epoch.new!(s + 36, -1, :tai), h)
    assert {:ok, ^first} = Utc.from_tai(Epoch.new!(s + 36, :tai), h)
  end

  test "split PyERFA UTC and TAI agree within 0.1 ns relative to midnight" do
    for [date, s, t | offset] <- JSON.decode!(File.read!("test/fixtures/utc_reference.json")) do
      day = Date.diff(Date.from_iso8601!(date), @base)
      u = %Utc{day: day, second: floor(s), femtoseconds: round((s - floor(s)) * @unit)}
      assert {:ok, tai} = Utc.to_tai(u)
      assert_in_delta Epoch.diff(tai, Epoch.new!(midnight(day), :tai)), t, 1.0e-10
      assert {:ok, ^u} = Utc.from_tai(tai)

      if offset != [] and s < 86400 do
        assert_in_delta LeapSeconds.tai_minus_utc(midnight(day) + s), hd(offset), 1.0e-12
        {:ok, count} = Utc.to_epoch(u)
        assert Epoch.convert!(count, :tai) == tai
        assert Epoch.convert!(tai, :utc) == count
      end
    end
  end

  defp decimal(s) do
    [a, b] = String.split(s, ".")
    String.to_integer(a <> String.pad_trailing(b, 15, "0"))
  end

  test "published rational offsets, exact signed steps and last valid ticks" do
    rows =
      for line <- File.stream!("priv/tai-utc.dat") |> Enum.take(14) do
        [_, jd, a, ref, b] =
          Regex.run(~r/=JD (\d+)\.5.*?=\s*([\d.]+).*?MJD - (\d+).*?X ([\d.]+)/, line)

        {String.to_integer(jd) - 2_400_000, decimal(a), String.to_integer(ref), decimal(b)}
      end

    rows = [{36934, decimal("1.4178180"), 37300, decimal("0.001296")} | rows]

    steps =
      for [{day, a, ref, b}, {v, c, ref2, rate}] <- Enum.chunk_every(rows, 2, 1, :discard) do
        for mjd <- [day, v - 1], sec <- [0, 43200] do
          x = Epoch.new!(midnight(mjd) + sec, :utc)
          expected = a + div(((mjd - ref) * 86400 + sec) * b, 86400)
          assert Epoch.convert!(x, :tai) == Epoch.new!(x.seconds, expected, :tai)
        end

        after_fs = c + (v - ref2) * rate
        step = after_fs - (a + (v - ref) * b)
        t = Epoch.new!(midnight(v), after_fs, :tai)
        assert Epoch.convert!(Epoch.new!(midnight(v), :utc), :tai) == t
        # First tick whose rounded TAI image reaches midnight, relative to 24h.
        den = 86400 * @unit
        cutoff = -Integer.floor_div(-(2 * step - 1) * den, 2 * (den + b))

        label = fn x ->
          %Utc{
            day: v - 1,
            second: 86400 + Integer.floor_div(x, @unit),
            femtoseconds: Integer.mod(x, @unit)
          }
        end

        last = label.(cutoff - 1)
        assert {:ok, prior} = Utc.to_tai(last)
        assert Epoch.compare(prior, t) == :lt
        assert {:ok, ^last} = Utc.from_tai(prior)
        assert {:error, _} = Utc.to_tai(label.(cutoff))
        assert {:ok, first} = Utc.from_tai(t)
        assert first.day == v and first.second == 0

        if step < 0 do
          assert Utc.format(last, precision: 0) == Utc.format(first, precision: 0)
          assert Utc.format(last, precision: 6) == Utc.format(label.(step), precision: 6)
        else
          assert Utc.format(last, precision: 6) == Utc.format(first)
        end

        div(step, 1_000_000_000)
      end

    assert steps == [
             5000,
             -50000,
             0,
             100_000,
             0,
             100_000,
             100_000,
             100_000,
             100_000,
             100_000,
             100_000,
             0,
             -100_000,
             107_758
           ]
  end

  test "monotone civil ticks round trip through TAI and TT over 1960–2100" do
    :rand.seed(:exsss, {2, 5, 13})

    for _ <- 1..5000 do
      day = 36934 + :rand.uniform(51500) - 1
      u = %Utc{day: day, second: :rand.uniform(86399) - 1, femtoseconds: :rand.uniform(@unit) - 1}
      {:ok, t} = Utc.to_tai(u)
      assert {:ok, ^u} = Utc.from_tai(t |> Epoch.convert!(:tt) |> Epoch.convert!(:tai))
      {:ok, e} = Utc.to_epoch(u)
      assert Epoch.compare(Epoch.convert!(Epoch.add(e, 0, 1), :tai), t) == :gt
      x = Epoch.add(t, 0, 1)
      {:ok, v} = Utc.from_tai(x)
      {:ok, y} = Utc.to_tai(v)
      assert abs(Epoch.diff(y, x)) <= if(day < 41317, do: 1.0e-15, else: 0)
    end
  end
end
