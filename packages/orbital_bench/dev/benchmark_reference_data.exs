# From orbital_bench: mix run dev/benchmark_reference_data.exs FINALS C04 SW_CSV NTP_LIST
alias Orbital.Astro.ReferenceData

formats = [:finals2000a, :eop_c04, :celestrak_sw_csv, :leap_seconds_list]
paths = System.argv()

unless length(paths) == length(formats),
  do: raise("expected finals, C04, space weather, NTP paths")

for {format, path} <- Enum.zip(formats, paths) do
  bytes = File.read!(path)
  lines = length(:binary.matches(bytes, "\n"))
  parse = fn -> ReferenceData.ingest(format, bytes, source: "local benchmark") end
  {:ok, _} = parse.()

  times =
    for _ <- 1..7 do
      :erlang.garbage_collect()
      {us, {:ok, _}} = :timer.tc(parse)
      us
    end

  # Shared tuple/binary references count once. Out-of-heap binary payloads are excluded.
  {:ok, result} = parse.()
  us = times |> Enum.sort() |> Enum.at(3)

  IO.inspect(%{
    format: format,
    input_bytes: byte_size(bytes),
    median_us: us,
    input_lines_per_second: round(lines * 1_000_000 / us),
    retained_heap_bytes: :erts_debug.size(result) * :erlang.system_info(:wordsize)
  })
end
