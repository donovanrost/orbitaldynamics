# From orbital_ccsds, run mix run ../orbital_bench/dev/epoch.exs
alias Orbital.Foundation.{Epoch, GnssTime}
alias Orbital.Ccsds.Epoch, as: CalendarEpoch

defmodule EpochTiming do
  def loop(0, _), do: :ok

  def loop(n, f) do
    f.()
    loop(n - 1, f)
  end

  def measure(label, fun, count \\ 200_000) do
    loop(div(count, 5), fun)

    samples =
      for _ <- 1..11 do
        {us, :ok} = :timer.tc(fn -> loop(count, fun) end)
        us * 1000 / count
      end

    sorted = Enum.sort(samples)
    IO.puts(Enum.join([label, Enum.at(sorted, 5), Enum.at(sorted, 1), Enum.at(sorted, 9)], ","))
  end
end

imported = 820_540_800.125
a = Epoch.new!(imported, :utc)
b = Epoch.new!(imported - 0.25, :utc)
gps = Epoch.convert!(a, :gps)
txt = "2026-01-01T12:00:00.123456789012345Z"
map = Epoch.to_map(a)
bytes = JSON.encode!(map)
EpochTiming.measure(:new, fn -> Epoch.new!(imported, :utc) end)
EpochTiming.measure(:new_exact, fn -> Epoch.new!(820_540_800, 125_000_000_000_000, :utc) end)
EpochTiming.measure(:add, fn -> Epoch.add(a, -0.312) end)
EpochTiming.measure(:add_exact, fn -> Epoch.add(a, -1, 5) end)
EpochTiming.measure(:diff, fn -> Epoch.diff(a, b) end)
EpochTiming.measure(:diff_exact, fn -> Epoch.diff_exact(a, b) end)
EpochTiming.measure(:compare, fn -> Epoch.compare(a, b) end)
EpochTiming.measure(:project, fn -> Epoch.to_seconds(a) end)
EpochTiming.measure(:gps, fn -> GnssTime.week(gps) end)

for {src, dst} <- [
      utc: :tai,
      tai: :utc,
      utc: :tdb,
      tt: :tcb,
      tai: :tt,
      tt: :tdb,
      gps: :tai,
      tai: :gps,
      galileo: :tai,
      tai: :galileo,
      beidou: :tai,
      tai: :beidou,
      glonass: :tai,
      tai: :glonass,
      glonass: :utc,
      utc: :glonass,
      tai: :tdb
    ] do
  e = Epoch.convert!(a, src)
  EpochTiming.measure("#{src}_#{dst}", fn -> Epoch.convert(e, dst) end)
end

EpochTiming.measure(:parse, fn -> CalendarEpoch.to_epoch(txt, "UTC") end, 20_000)
EpochTiming.measure(:format, fn -> CalendarEpoch.format(a) end, 10_000)
EpochTiming.measure(:encode, fn -> JSON.encode!(Epoch.to_map(a)) end, 20_000)
EpochTiming.measure(:decode, fn -> Epoch.from_map(JSON.decode!(bytes)) end, 20_000)

alias Orbital.Foundation.Utc

for {name, text} <- [
      modern: "2026-01-01T12:00:00.125Z",
      historical: "1965-04-01T12:00:00.125Z",
      leap: "2016-12-31T23:59:60.5Z"
    ] do
  {:ok, u} = Utc.parse(text)
  {:ok, t} = Utc.to_tai(u)
  EpochTiming.measure("#{name}_to_tai", fn -> Utc.to_tai(u) end)
  EpochTiming.measure("#{name}_from_tai", fn -> Utc.from_tai(t) end)

  if name == :leap do
    EpochTiming.measure(:leap_parse, fn -> Utc.parse(text) end, 20_000)
    EpochTiming.measure(:leap_format, fn -> Utc.format(u) end, 20_000)
  end

  if name == :historical do
    {:ok, e} = Utc.to_epoch(u)
    EpochTiming.measure(:historical_epoch_to_tai, fn -> Epoch.convert(e, :tai) end)
  end
end

glo = Epoch.convert!(a, :glonass)
EpochTiming.measure(:from_week, fn -> GnssTime.from_week(:gps, 2048, 1, 123) end)
EpochTiming.measure(:resolve_week, fn -> GnssTime.resolve_week(:gps, 213, 10, gps) end)
EpochTiming.measure(:glonass_day, fn -> GnssTime.glonass_day(glo) end)
