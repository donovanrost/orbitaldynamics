# RADIATION_DATA=/path/to/files mix run dev/benchmark.exs
Code.require_file("../test/support/orbit.ex", __DIR__)
alias Orbital.Radiation.{Orbit, TrappedFlux, Regions, Spectrum}
alias Orbital.Astro.EarthOrientation.Parameters
alias Orbital.Foundation.Frame

measure = fn label, n, fun ->
  {us, result} = :timer.tc(fun)
  IO.puts("#{label}  #{us} µs total  #{Float.round(us / n, 4)} µs/unit")
  result
end

for name <- [:ae8min, :ae8max, :ap8min, :ap8max] do
  root = System.fetch_env!("RADIATION_DATA")
  map = File.read!(Path.join(root, "#{name}.asc"))

  field =
    File.read!(Path.join(root, if(name == :ap8max, do: "gsfc66.dat", else: "jensen_cain_62.dat")))

  prepare = fn -> TrappedFlux.prepare!(name, map, field) end
  measure.("#{name} first prepare", 1, prepare)

  measure.("#{name} warm prepare", 100, fn ->
    for _ <- 1..100, reduce: nil do
      _ -> prepare.()
    end
  end)
end

m = Orbit.model(:ap8min)
es = [0.2, 0.5, 1, 2, 5, 10, 20, 40, 60, 100]
{:ok, p} = Parameters.new(Map.new(Parameters.fields(), &{&1, 0.0}))
source = Orbit.source(:leo, 1, Frame.gcrf())

states =
  measure.("source states", 8641, fn ->
    for t <- 0..86400//10, do: elem(Orbital.Events.EventSearch.Source.at(source, t), 1)
  end)

pts = measure.("transform alone", 8641, fn -> TrappedFlux.positions!(states, p) end)

measure.("native empty-grid dispatch, decode and pack", 864_100, fn ->
  for _ <- 1..100, reduce: nil do
    _ -> Orbital.Radiation.Native.evaluate(m.resource, pts, true, [])
  end
end)

measure.("day ITRF", 8641, fn -> TrappedFlux.sample(m, Orbit.source(:leo), es, step_s: 10) end)

day =
  measure.("day GCRF to ITRF", 8641, fn ->
    TrappedFlux.sample(m, source, es, step_s: 10, earth_orientation: p)
  end)

pairs =
  for i <- 0..8640 do
    c = Spectrum.coordinates(day, i)
    {c.l, c.b_over_b0}
  end

measure.("lookup per energy", 8641 * 10 * 20, fn ->
  for _ <- 1..20, reduce: nil do
    _ -> TrappedFlux.lookup(m, pairs, es)
  end
end)

for kind <- [:leo, :gto], step <- [10, 30, 60] do
  s = Orbit.source(kind)
  result = TrappedFlux.sample(m, s, [10], step_s: step) |> Spectrum.fluence()
  IO.inspect({kind, step, hd(result.bins).integral_fluence})
end

s = Orbit.source(:leo)
q = Regions.quantity(m, :integral, energy_mev: 10)

for {label, f} <- [scalar: %{q | scan_batch: nil}, batch: q] do
  {:ok, r} =
    measure.("events #{label}", 1, fn -> Regions.crossings(s, f, 130, Orbit.controls(s)) end)

  IO.inspect(Enum.map(r.windows, &{&1.starts_at_s, &1.ends_at_s}))
end

{:ok, timeline} = Orbital.Astro.EarthOrientation.Timeline.prepare(p, source.start, source.stop)

for {label, policy} <- [exact: {:iers, p, :exact}, bare: p, prepared: timeline] do
  q = Regions.quantity(m, :integral, energy_mev: 10, earth_orientation: policy)

  {:ok, _} =
    measure.("GCRF events #{label}", 1, fn ->
      Regions.crossings(source, q, 130, Orbit.controls(source))
    end)
end

year = Orbit.source(:leo, 365)

spectrum = measure.("year ITRF", 525_601, fn -> TrappedFlux.sample(m, year, es, step_s: 60) end)
measure.("year fluence", 525_601, fn -> Spectrum.fluence(spectrum) end)
