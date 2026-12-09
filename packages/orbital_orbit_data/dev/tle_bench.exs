# Run with mix run dev/tle_bench.exs from orbital_orbit_data.
alias Orbital.OrbitData.{Sgp4Elements, Tle}

defmodule TleBench do
  def measure(label, count, fun) do
    fun.()

    times =
      for _ <- 1..5 do
        :erlang.garbage_collect()
        {us, _} = :timer.tc(fun)
        us / count
      end

    IO.puts("#{label}: #{Float.round(Enum.at(Enum.sort(times), 2), 3)} µs/record")
  end

  # Compare identical inputs in fresh workers. VM-wide GC counters include any
  # runtime background work, so run this diagnostic in an otherwise idle VM.
  def profile_eager(text, count, heap_words) do
    Task.async(fn ->
      :erlang.process_flag(:min_heap_size, heap_words)
      :erlang.garbage_collect()
      {before_gc, _, _} = :erlang.statistics(:garbage_collection)
      {us, rows} = :timer.tc(fn -> Tle.decode_many(text) end)
      {after_gc, _, _} = :erlang.statistics(:garbage_collection)
      ^count = length(rows)
      {us / count, after_gc - before_gc}
    end)
    |> Task.await(:infinity)
  end

  def renumber(line, id) do
    body = binary_part(line, 0, 2) <> id <> binary_part(line, 7, 61)

    sum =
      for <<c <- body>>, reduce: 0 do
        n when c in ?0..?9 -> n + c - ?0
        n when c == ?- -> n + 1
        n -> n
      end

    body <> Integer.to_string(rem(sum, 10))
  end
end

fixtures = Path.expand("../test/fixtures/tle", __DIR__)

pairs =
  Path.join(fixtures, "SGP4-VER.TLE")
  |> File.stream!()
  |> Enum.filter(&String.starts_with?(&1, ["1 ", "2 "]))
  |> Enum.chunk_every(2)
  # The legacy metadata adapter rejects blank ephemeris types.
  |> Enum.reject(fn [first, _] -> :binary.at(first, 62) == 32 end)
  |> List.to_tuple()

count = 30_000

records =
  for n <- 1..count do
    id = n |> Integer.to_string() |> String.pad_leading(5, "0")
    elem(pairs, rem(n - 1, tuple_size(pairs))) |> Enum.map_join("\n", &TleBench.renumber(&1, id))
  end

each = fn fun -> Enum.each(records, fn s -> {:ok, _} = fun.(s) end) end
TleBench.measure("metadata", count, fn -> each.(&Orbital.OrbitData.inspect_tle/1) end)

unless "--baseline" in System.argv() do
  text = Enum.join(records, "\n")
  TleBench.measure("single decode", count, fn -> each.(&Tle.decode/1) end)
  TleBench.measure("eager catalog", count, fn -> ^count = length(Tle.decode_many(text)) end)

  if "--gc" in System.argv() do
    for heap_words <- [233, 8_000_000] do
      samples = for _ <- 1..5, do: TleBench.profile_eager(text, count, heap_words)
      {time, collections} = samples |> Enum.sort() |> Enum.at(2)

      IO.puts(
        "eager fresh worker (min #{heap_words} words): #{Float.round(time, 3)} µs/record; #{collections} collections in median timing run"
      )
    end
  end

  path = Path.join(System.tmp_dir!(), "tle-bench-#{System.pid()}")
  File.write!(path, text)

  try do
    stream = fn -> File.stream!(path, :line, [:read_ahead]) |> Tle.stream() end

    TleBench.measure("file stream", count, fn ->
      ^count = Enum.reduce(stream.(), 0, fn {:ok, _}, n -> n + 1 end)
    end)

    # A fresh worker only owns its line stream. Sample its BEAM memory after
    # each record in a separate run so sampling does not bias the timings.
    peak =
      Task.async(fn ->
        Enum.reduce(stream.(), 0, fn {:ok, _}, peak ->
          max(peak, elem(Process.info(self(), :memory), 1))
        end)
      end)
      |> Task.await(:infinity)

    IO.puts("stream peak sampled worker bytes: #{peak}")
  after
    File.rm!(path)
  end

  kvn =
    File.read!(Path.join(fixtures, "vanguard.kvn"))
    |> String.replace("= .", "= 0.")
    |> String.replace(~r/(CREATION_DATE\s*=)[ \t]*\r?\n/, "\\1 2026-12-09T00:00:00Z\n")
    |> String.replace(~r/(ORIGINATOR\s*=)[ \t]*\r?\n/, "\\1 BENCH\n")

  {:ok, msg} = Orbital.Ccsds.Omm.decode(kvn)

  TleBench.measure("OMM KVN decode", count, fn ->
    Enum.each(1..count, fn _ -> {:ok, _} = Orbital.Ccsds.Omm.decode(kvn) end)
  end)

  TleBench.measure("decoded OMM to elements", count, fn ->
    Enum.each(1..count, fn _ -> {:ok, _} = Sgp4Elements.from_omm(msg) end)
  end)
end
