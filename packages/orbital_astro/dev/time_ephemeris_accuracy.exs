alias Orbital.Astro.Environment.{Ephemeris, TimeEphemeris}
alias Orbital.Foundation.{Epoch, TimeScale}

{:ok, k} =
  Ephemeris.load(
    System.get_env("DE440T_KERNEL", "test/fixtures/time_ephemeris/de440t-excerpt.bsp")
  )

s = Enum.find(k.segments, &(&1.target == 1_000_000_001))
{:ok, p} = TimeEphemeris.prepare(k, {Epoch.new!(s.lo), Epoch.new!(s.hi)})
fb = fn t -> TimeScale.tt_minus_tdb(t, :fairhead_bretagnon) end

[rows] = System.argv()

File.stream!(rows)
|> Enum.reduce(%{}, fn row, stats ->
  [time, x, v, erfa] = row |> String.trim() |> String.split(",")
  t = String.to_integer(time)
  {:ok, {value, rate}} = TimeEphemeris.value_and_rate(p, t)
  series = fb.(t)

  errors = [
    reader: value - String.to_float(x),
    rate: rate - String.to_float(v),
    fb: value - series,
    fb_rate: rate - (fb.(t + 100) - fb.(t - 100)) / 200,
    erfa: series + String.to_float(erfa),
    circular: value - TimeScale.tt_minus_tdb(t)
  ]

  periods = if abs(t) <= 3_155_760_000, do: [:all, :central], else: [:all]

  for period <- periods, {key, d} <- errors, reduce: stats do
    acc ->
      Map.update(acc, {period, key}, {1, abs(d), d * d}, fn {n, m, sum} ->
        {n + 1, max(abs(d), m), sum + d * d}
      end)
  end
end)
|> Enum.sort()
|> Enum.each(fn {key, {n, m, sum}} ->
  IO.inspect({key, n, m, :math.sqrt(sum / n)}, label: "count, max, RMS")
end)
