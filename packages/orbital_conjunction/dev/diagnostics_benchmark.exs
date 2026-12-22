# Run from orbital_conjunction with ERL_FLAGS='+S 1:1' mix run dev/diagnostics_benchmark.exs
alias Orbital.Conjunction.{Cdm, Disc, Encounter, Kepler}
base = "test/fixtures/cara"
bytes = JSON.decode!(:zlib.gunzip(File.read!(Path.join(base, "messages.json.gz"))))

cases =
  for row <- JSON.decode!(File.read!(Path.join(base, "cdms.json"))) do
    {:ok, msg} = Orbital.Ccsds.Cdm.decode(bytes[row["id"]], profile: :producer)
    {msg, row["radius_km"]}
  end

stats = fn samples ->
  rows = Enum.sort(samples)

  {Enum.at(rows, div(length(rows), 2)), Enum.at(rows, ceil(0.99 * length(rows)) - 1),
   List.last(rows)}
end

for opts <- [
      [],
      [max_probability: true],
      [offset_variation: true],
      [max_probability: true, offset_variation: true]
    ] do
  run = fn ->
    for {m, r} <- cases do
      start = System.monotonic_time(:nanosecond)
      {:ok, res} = Cdm.assess(m, [radius_km: r] ++ opts)
      {(System.monotonic_time(:nanosecond) - start) / 1000, res}
    end
  end

  run.()
  results = Enum.flat_map(1..5, fn _ -> run.() end)
  IO.inspect({opts, stats.(Enum.map(results, &elem(&1, 0)))}, label: "median, p99, max (µs)")

  if opts[:offset_variation] do
    IO.inspect(stats.(Enum.map(results, fn {_, r} -> r.offset_variation.evaluations end)),
      label: "Pc sample count"
    )
  end
end

# Per-function accounting in a separate pass keeps tracing out of latency samples.
for mfa <- [{Kepler, :at, 2}, {Encounter, :project, 5}, {Disc, :probability, 5}] do
  :erlang.trace_pattern(mfa, true, [:call_time])
  :erlang.trace(self(), true, [:call])
  for {m, r} <- cases, do: Cdm.assess(m, radius_km: r, offset_variation: true)
  :erlang.trace(self(), false, [:call])
  {:call_time, rows} = :erlang.trace_info(mfa, :call_time)
  [{_, calls, s, us}] = Enum.filter(rows, fn {pid, _, _, _} -> pid == self() end)
  :erlang.trace_pattern(mfa, false, [:call_time])

  IO.inspect({mfa, calls / length(cases), (s * 1.0e6 + us) / length(cases)},
    label: "mean calls and µs per CDM"
  )
end
