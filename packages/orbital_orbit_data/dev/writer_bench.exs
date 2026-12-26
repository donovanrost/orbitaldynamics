# mix run dev/writer_bench.exs 500000
Code.require_file("tle_members.exs", __DIR__)
alias Orbital.OrbitData.{Catalog, Tle, Sgp4Elements}
alias Orbital.Ccsds.{Header, Omm, Ndm}

defmodule WriterBench do
  def snapshot(n) do
    {:ok, s} = Catalog.ingest(TleMembers.members(n), source: "benchmark")
    s
  end

  defp rss do
    {s, 0} = System.cmd("ps", ["-o", "rss=", "-p", System.pid()])
    s |> String.trim() |> String.to_integer()
  end

  defp monitor(peak) do
    receive do
      :done -> max(peak, rss())
    after
      50 -> monitor(max(peak, rss()))
    end
  end

  def run(s, n, kind, path) do
    h = %Header{originator: "BENCH", creation_date: "2026-01-01T00:00:00"}
    sink = File.stream!(path, [:write, :raw, :binary])

    write = fn ->
      result =
        if kind == :tle,
          do: Catalog.write_tle(s, sink),
          else: Catalog.write_omm(s, sink, header: h, format: kind)

      {:ok, %{rows_written: ^n}} = result
    end

    :erlang.garbage_collect()
    baseline = rss()
    task = Task.async(fn -> monitor(baseline) end)
    write.()
    times = for _ <- 1..5, do: elem(:timer.tc(write), 0)
    send(task.pid, :done)
    peak = Task.await(task)
    us = Enum.at(Enum.sort(times), 2) / n
    IO.inspect({kind, n, us, round(1_000_000 / us), (peak - baseline) / 1024, times})
    File.rm!(path)
  end

  # Include typed entry reconstruction and message validation. Chunk the
  # resulting iodata like the packed writer so file calls do not dominate.
  def baseline(s, kind, path) do
    n = min(100_000, Catalog.size(s))
    h = %Header{originator: "BENCH", creation_date: "2026-01-01T00:00:00"}

    write = fn ->
      0..(n - 1)
      |> Stream.chunk_every(512)
      |> Stream.map(fn rows ->
        data =
          Enum.map(rows, fn row ->
            {:sgp4, e} = Catalog.entry(s, row).orbit

            if kind == :tle do
              {:ok, b} = Tle.encode(e)
              b
            else
              {:ok, msg} = Sgp4Elements.to_omm(e, header: h)
              msg
            end
          end)

        case kind do
          :tle ->
            IO.iodata_to_binary(data)

          :kvn ->
            Enum.map_join(data, fn m ->
              {:ok, b} = Omm.encode(m)
              b
            end)

          :xml ->
            {:ok, b} = Orbital.Ccsds.encode_ndm(%Ndm{messages: data})
            b
        end
      end)
      |> Stream.into(File.stream!(path, [:write, :raw, :binary]))
      |> Stream.run()
    end

    write.()
    times = for _ <- 1..5, do: elem(:timer.tc(write), 0)
    IO.inspect({:struct, kind, n, Enum.at(Enum.sort(times), 2) / n})
    File.rm!(path)
  end
end

n = String.to_integer(List.first(System.argv(), "500000"))
IO.inspect({:schedulers, System.schedulers_online()})
s = WriterBench.snapshot(n)
path = Path.join(System.tmp_dir!(), "writer-#{System.pid()}.tmp")
kinds = if "--tle-only" in System.argv(), do: [:tle], else: [:tle, :kvn, :xml]
for kind <- kinds, do: WriterBench.run(s, n, kind, path)

if "--baseline" in System.argv(),
  do: for(kind <- kinds, do: WriterBench.baseline(s, kind, path))
