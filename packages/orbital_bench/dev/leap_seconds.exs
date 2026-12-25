# From orbital_astro run mix run ../orbital_bench/dev/leap_seconds.exs
alias Orbital.Astro.EarthOrientation.{Series, Timeline}
alias Orbital.Foundation.{Epoch, Frame, LeapSeconds, TimeScale}

defmodule ConversionBench do
  def loop(0, _), do: :ok

  def loop(n, f) do
    f.()
    loop(n - 1, f)
  end

  def measure(label, n, f) do
    loop(div(n, 5), f)

    times =
      for _ <- 1..11 do
        {us, :ok} = :timer.tc(fn -> loop(n, f) end)
        Float.round(us * 1000 / n, 2)
      end

    sorted = Enum.sort(times)
    IO.inspect({label, Enum.at(sorted, 5), Enum.at(sorted, 1), Enum.at(sorted, 9)})
  end
end

bytes = File.read!("test/fixtures/earth_orientation/leap.txt")
utc = Epoch.new!(820_540_800.0, :utc)
tai = Epoch.new!(820_540_837.0, :tai)
sample = Epoch.new!((57754.25 - 51544.5) * 86400, :utc)
IO.puts("ns/call median p10 p90")

options =
  if Code.ensure_loaded?(LeapSeconds) and function_exported?(LeapSeconds, :pin, 3) do
    publication = File.read!("../orbital_foundation/priv/leap-seconds.list")

    {:ok, h} =
      apply(LeapSeconds, :pin, [publication, :leap_seconds_list, LeapSeconds.dataset().sha256])

    [[], [leap_seconds: h]]
  else
    [[]]
  end

for opts <- options do
  {:ok, s} = Series.parse(bytes, opts)
  {:ok, tl} = Timeline.prepare(s, sample, Epoch.add(sample, 100))
  {:ok, p} = Series.parameters(s, sample, :allow)
  IO.inspect({opts != [], :erts_debug.flat_size(s), :erts_debug.flat_size(p)})

  for {e, target} <- [{utc, :tai}, {tai, :utc}, {utc, :tdb}] do
    ConversionBench.measure({e.scale, target}, 500_000, fn -> Epoch.convert(e, target, opts) end)
  end

  for t <- [820_540_800.0, -788_918_400.0] do
    f =
      case opts do
        [] -> fn -> TimeScale.utc_to_tai(t) end
        [leap_seconds: h] -> fn -> TimeScale.utc_to_tai(t, h) end
      end

    ConversionBench.measure(t, 1_000_000, f)
  end

  ConversionBench.measure(:series, 50_000, fn -> Series.parameters(s, sample, :allow) end)

  ConversionBench.measure(:rotation, 20_000, fn ->
    Timeline.rotation_at(tl, sample, Frame.gcrf())
  end)
end
