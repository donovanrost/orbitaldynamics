# mix run dev/catalog_bench.exs 30000 50000 500000
alias Orbital.Astro.ReferenceData.Policy
alias Orbital.OrbitData.{Catalog, Tle}
alias Orbital.OrbitData.Catalog.CovariancePolicy

defmodule CatalogBench do
  def line(raw, id, designator) do
    <<prefix::binary-size(2), _::binary-size(5), rest::binary-size(61), _::binary>> = raw
    body = prefix <> id <> rest

    body =
      if prefix == "1 ",
        do: binary_part(body, 0, 9) <> designator <> binary_part(body, 17, 51),
        else: body

    sum =
      for <<c <- body>>, reduce: 0 do
        n when c in ?0..?9 -> n + c - ?0
        n when c == ?- -> n + 1
        n -> n
      end

    body <> Integer.to_string(rem(sum, 10))
  end

  def members(n) do
    pairs =
      Path.join(__DIR__, "../test/fixtures/tle/SGP4-VER.TLE")
      |> File.stream!()
      |> Enum.filter(&String.starts_with?(&1, ["1 ", "2 "]))
      |> Enum.chunk_every(2)
      |> List.to_tuple()

    for shard <- 0..div(n - 1, 90000) do
      rows =
        for j <- 0..(min(n - 90000 * shard, 90000) - 1) do
          i = j + 90000 * shard
          id = Integer.to_string(j + 1) |> String.pad_leading(5, "0")

          piece =
            <<?A + div(i, 676_000), ?A + rem(div(i, 26000), 26), ?A + rem(div(i, 1000), 26)>>

          des = "24" <> String.pad_leading(Integer.to_string(rem(i, 1000)), 3, "0") <> piece
          [a, b] = elem(pairs, rem(i, tuple_size(pairs)))
          [line(a, id, des), "\n", line(b, id, des), "\n"]
        end

      {"part-#{shard}", IO.iodata_to_binary(rows), %{format: :tle, namespace: "SHARD_#{shard}"}}
    end
  end

  def median(fun) do
    fun.()

    for _ <- 1..5 do
      :erlang.garbage_collect()
      elem(:timer.tc(fun), 0)
    end
    |> Enum.sort()
    |> Enum.at(2)
  end

  # A fresh receiver sees only the copied snapshot and its referenced binaries.
  def memory(snapshot) do
    task =
      Task.async(fn ->
        receive do
          {:snapshot, copy} -> retained(copy)
        end
      end)

    send(task.pid, {:snapshot, snapshot})
    Task.await(task, :infinity)
  end

  defp retained(snapshot) do
    :erlang.garbage_collect()
    {:memory, heap} = Process.info(self(), :memory)
    {:binary, bins} = Process.info(self(), :binary)
    binaries = Enum.sum_by(Enum.uniq_by(bins, &elem(&1, 0)), &elem(&1, 1))
    n = tuple_size(snapshot.entries)

    %{
      receiver_bytes_per_entry: (heap + binaries) / n,
      flat_bytes_per_entry: :erts_debug.flat_size(snapshot) * :erlang.system_info(:wordsize) / n
    }
  end

  def ndm(n) do
    alias Orbital.Ccsds.Omm

    {:ok, msg} =
      Application.app_dir(:orbital_orbit_data, "priv/catalog/mean.omm")
      |> File.read!()
      |> Omm.decode()

    {:ok, xml} = Omm.encode(msg, format: :xml)
    [_, root] = String.split(xml, "<omm", parts: 2)

    doc =
      IO.iodata_to_binary([
        "<ndm>",
        Enum.map(1..n, fn i ->
          ["<omm", String.replace(root, "123456789", Integer.to_string(i))]
        end),
        "</ndm>"
      ])

    members = [{"mean.xml", doc, %{format: :omm, namespace: "SATCAT"}}]

    raw =
      median(fn ->
        {:ok, msgs} = Orbital.Ccsds.decode_ndm(doc)
        ^n = length(msgs)
      end)

    build =
      median(fn ->
        {:ok, s} = Catalog.ingest(members, source: "bench")
        ^n = tuple_size(s.entries)
      end)

    IO.inspect(%{ndm_objects: n, raw_us_per_entry: raw / n, build_us_per_entry: build / n})
  end

  def lookups(s, fun) do
    times =
      for i <- 1..10000 do
        row = elem(s.entries, rem(i * 7919, tuple_size(s.entries)))
        t = System.monotonic_time(:nanosecond)
        fun.(row)
        System.monotonic_time(:nanosecond) - t
      end
      |> Enum.sort()

    {Enum.at(times, 5000), Enum.at(times, 9900)}
  end
end

for arg <- System.argv() do
  n = String.to_integer(arg)
  members = CatalogBench.members(n)

  build = fn ->
    {:ok, s} = Catalog.ingest(members, source: "benchmark")
    s
  end

  raw =
    CatalogBench.median(fn ->
      for {_, b, _} <- members do
        Enum.each(Tle.stream(:binary.split(b, "\n", [:global])), fn {:ok, _} -> :ok end)
      end
    end)

  build_us = CatalogBench.median(build)
  s = build.()
  {:ok, p} = Policy.parse(%{})
  epoch = Catalog.Entry.epoch(elem(s.entries, 0))

  time =
    CatalogBench.median(fn ->
      Catalog.assess(s, {epoch, Orbital.Foundation.Epoch.shift(epoch, 86400)}, p)
    end)

  {:ok, cp} =
    CovariancePolicy.parse(%{
      "model" => "constant_rtn_position_sigma",
      "model_id" => "example",
      "units" => "km",
      "sigma_rtn" => [1, 2, 3]
    })

  cost =
    CatalogBench.median(fn ->
      for i <- 0..(n - 1), reduce: nil do
        _ -> Catalog.covariance(elem(s.entries, i), cp, epoch)
      end
    end)

  IO.inspect(%{
    n: n,
    raw_us_per_entry: raw / n,
    build_us_per_entry: build_us / n,
    memory: CatalogBench.memory(s),
    span_ms: time / 1000,
    assumed_us_per_entry: cost / n,
    primary_ns_p50_p99: CatalogBench.lookups(s, &Catalog.fetch(s, &1.id)),
    alias_ns_p50_p99: CatalogBench.lookups(s, &Catalog.by_alias(s, hd(&1.aliases)))
  })

  if n == 50000 do
    named =
      for {name, b, d} <- members do
        {name,
         Regex.replace(~r/^1 /m, b, "0 " <> String.duplicate("SYNTHETIC-NAME-", 6) <> "\n1 "), d}
      end

    {:ok, named_snapshot} = Catalog.ingest(named, source: "benchmark")
    IO.inspect(CatalogBench.memory(named_snapshot), label: "3-line long-name memory")
    CatalogBench.ndm(1000)

    more =
      for {name, fmt} <- [{"mean.omm", :omm}, {"state.opm", :opm}] do
        {name, File.read!(Application.app_dir(:orbital_orbit_data, "priv/catalog/" <> name)),
         %{format: fmt, namespace: "EXAMPLE"}}
      end

    IO.inspect(
      CatalogBench.median(fn ->
        {:ok, _} = Catalog.ingest(members ++ more, source: "benchmark")
      end) / 1000,
      label: "mixed build ms"
    )
  end
end
