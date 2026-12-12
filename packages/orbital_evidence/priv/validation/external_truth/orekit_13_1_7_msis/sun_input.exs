# Match the propagation's Sun to isolate the atmospheric contribution.
alias Orbital.Astro.Environment.{AnalyticSun, EphemerisTime}
[start, path] = System.argv()
day = Date.from_iso8601!(start)
epoch = Date.diff(day, ~D[2000-01-01]) * 86400 - 43200

File.open!(path, [:write], fn io ->
  for dt <- -120..259_320//120 do
    pos = AnalyticSun.position(%AnalyticSun{}, EphemerisTime.tdb(epoch + dt, :utc))
    IO.puts(io, Enum.join([dt | Tuple.to_list(pos)], ","))
  end
end)
