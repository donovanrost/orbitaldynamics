# From orbital_ccsds, run mix run ../orbital_bench/dev/epoch.exs
alias Orbital.Foundation.Epoch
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
EpochTiming.measure(:gps, fn -> Epoch.gps_week(gps) end)

for {src, dst} <- [utc: :tai, tai: :utc, utc: :tdb, tt: :tcb] do
  e = Epoch.convert!(a, src)
  EpochTiming.measure("#{src}_#{dst}", fn -> Epoch.convert(e, dst) end)
end

EpochTiming.measure(:parse, fn -> CalendarEpoch.to_epoch(txt, "UTC") end, 20_000)
EpochTiming.measure(:format, fn -> CalendarEpoch.format(a) end, 10_000)
EpochTiming.measure(:encode, fn -> JSON.encode!(Epoch.to_map(a)) end, 20_000)
EpochTiming.measure(:decode, fn -> Epoch.from_map(JSON.decode!(bytes)) end, 20_000)
