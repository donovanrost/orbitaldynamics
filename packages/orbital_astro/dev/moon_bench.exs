# ERL_FLAGS="+S 1:1" mix run dev/moon_bench.exs
alias Orbital.Astro.Environment.{AnalyticMoon, AnalyticSun, Ephemeris}
alias Orbital.Foundation.Epoch

defmodule MoonTiming do
  def measure(label, n, f) do
    f.()

    samples =
      for _ <- 1..7 do
        :erlang.garbage_collect()
        {_, w, _} = :erlang.statistics(:garbage_collection)
        {:reductions, r} = Process.info(self(), :reductions)
        {time, _} = :timer.tc(f)
        {:reductions, r2} = Process.info(self(), :reductions)
        :erlang.garbage_collect()
        {_, w2, _} = :erlang.statistics(:garbage_collection)
        {time / n, (r2 - r) / n, (w2 - w) / n}
      end

    IO.inspect({label, Enum.at(Enum.sort(samples), 3)})
  end
end

t = 820_497_600
window = fn days -> {Epoch.new!(t, :tdb), Epoch.new!(t + days * 86400 - 1, :tdb)} end
{:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
times = for i <- 0..9999, do: t + 3153 * i

for mod <- [AnalyticMoon, AnalyticSun], days <- [1, 30, 365] do
  w = window.(days)
  MoonTiming.measure({mod, days}, 1, fn -> mod.prepare(w) end)
end

MoonTiming.measure(:direct, 10000, fn -> Enum.each(times, &AnalyticMoon.position/1) end)

for outputs <- [:position, :state] do
  {:ok, spk} =
    Ephemeris.prepare(k, :moon, :earth, window.(365), axes: :eci_j2000, outputs: outputs)

  {:ok, fit} = AnalyticMoon.prepare(window.(365), outputs: outputs)

  for {name, h} <- [spk: spk, fit: fit] do
    IO.inspect({name, outputs, :erlang.external_size(h)})
    f = if outputs == :position, do: &Ephemeris.position/2, else: &Ephemeris.state/2
    MoonTiming.measure({name, outputs}, 10000, fn -> Enum.each(times, &f.(h, &1)) end)
    MoonTiming.measure({name, outputs, :batch}, 10000, fn -> Ephemeris.batch(h, times) end)
  end
end
