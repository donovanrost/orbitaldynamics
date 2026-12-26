alias Orbital.Astro.Environment.{Ephemeris, EphemerisTime, TimeEphemeris}
alias Orbital.Foundation.Epoch

bench = fn label, n, fun ->
  run = fn ->
    for _ <- 1..n, reduce: nil do
      _ -> fun.()
    end
  end

  run.()
  samples = for _ <- 1..9, do: elem(:timer.tc(run), 0) * 1000 / n

  IO.inspect(
    Enum.map(
      [Enum.min(samples), Enum.at(Enum.sort(samples), 4), Enum.max(samples)],
      &Float.round(&1, 2)
    ),
    label: label <> " ns min/median/max"
  )
end

t = 820_000_000
tt = Epoch.new!(t, :tt)
tdb = Epoch.new!(t, :tdb)
{:ok, k} = Ephemeris.load("test/fixtures/ephemeris/de440s-excerpt.bsp")
{:ok, p} = Ephemeris.prepare(k, :moon, :earth, {tdb, tdb})

for opts <- [[], [tdb_model: :fairhead_bretagnon]] do
  n = if opts == [], do: 500_000, else: 5000
  bench.("TT→TDB #{inspect(opts)}", n, fn -> Epoch.convert(tt, :tdb, opts) end)
  bench.("TDB→TT #{inspect(opts)}", n, fn -> Epoch.convert(tdb, :tt, opts) end)
end

bench.("query", 500_000, fn ->
  EphemerisTime.query_time([seconds_since_j2000: t, time_scale: :tt], [])
end)

bench.("state", 100_000, fn -> Ephemeris.state(p, t) end)

{:ok, k} =
  Ephemeris.load(
    System.get_env("DE440T_KERNEL", "test/fixtures/time_ephemeris/de440t-excerpt.bsp")
  )

for years <- if(System.get_env("DE440T_KERNEL"), do: [1, 100], else: [1]) do
  prepare = fn ->
    TimeEphemeris.prepare(k, {Epoch.add(tdb, -1), Epoch.add(tdb, 31_557_600 * years - 1)})
  end

  {:ok, model} = prepare.()

  binaries =
    for {_, _, _, _, {_, _, _, records}} <- model.pieces,
        {_, _, x, v} <- Tuple.to_list(records),
        reduce: 0 do
      n -> n + byte_size(x) + byte_size(v)
    end

  IO.inspect((:erts_debug.size(model) * :erlang.system_info(:wordsize) + binaries) / years,
    label: "heap + coefficient bytes/year, #{years} years"
  )

  IO.inspect(:erlang.external_size(model) / years, label: "serialized bytes/year, #{years} years")
  bench.("prepare #{years} years", if(years == 1, do: 30, else: 1), prepare)

  if years == 1 do
    opts = [tdb_model: model]
    {:ok, _} = Epoch.convert(tt, :tdb, opts)
    {:ok, _} = Epoch.convert(tdb, :tt, opts)
    bench.("kernel TT→TDB", 100_000, fn -> Epoch.convert(tt, :tdb, opts) end)
    bench.("kernel TDB→TT", 100_000, fn -> Epoch.convert(tdb, :tt, opts) end)
    bench.("value", 200_000, fn -> TimeEphemeris.value(model, t) end)
    bench.("value and rate", 100_000, fn -> TimeEphemeris.value_and_rate(model, t) end)
    times = Enum.map(0..999, &(t + &1 * 31000))
    bench.("batch of 1000", 100, fn -> TimeEphemeris.batch(model, times) end)
  end
end
