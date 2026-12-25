# mix run dev/catalog_bench.exs 10000 100000 500000
alias Orbital.Astro.ReferenceData.Policy
alias Orbital.OrbitData.{Catalog, Tle}
alias Orbital.OrbitData.Catalog.CovariancePolicy

Code.require_file("tle_members.exs", __DIR__)

defmodule CatalogBench do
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
    parent = self()

    task =
      Task.async(fn ->
        receive do
          {:snapshot, copy} ->
            send(parent, :received)
            retained(copy)
        end
      end)

    {us, _} =
      :timer.tc(fn ->
        send(task.pid, {:snapshot, snapshot})

        receive do
          :received -> :ok
        end
      end)

    Map.put(Task.await(task, :infinity), :send_us, us)
  end

  defp retained(snapshot) do
    :erlang.garbage_collect()
    {:memory, heap} = Process.info(self(), :memory)
    {:binary, bins} = Process.info(self(), :binary)
    binaries = Enum.sum_by(Enum.uniq_by(bins, &elem(&1, 0)), &elem(&1, 1))
    n = Catalog.size(snapshot)

    %{
      receiver_bytes_per_entry: (heap + binaries) / n,
      flat_storage_bytes_per_entry:
        :erts_debug.flat_size(Map.take(snapshot, [:store, :epoch_range, :primary, :aliases])) *
          :erlang.system_info(:wordsize) / n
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
        {:ok, %Orbital.Ccsds.Ndm{messages: msgs}} = Orbital.Ccsds.decode_ndm(doc)
        ^n = length(msgs)
      end)

    build =
      median(fn ->
        {:ok, s} = Catalog.ingest(members, source: "bench")
        ^n = Catalog.size(s)
      end)

    IO.inspect(%{ndm_objects: n, raw_us_per_entry: raw / n, build_us_per_entry: build / n})
  end

  def lookups(keys, fun) do
    times =
      for key <- keys do
        t = System.monotonic_time(:nanosecond)
        fun.(key)
        System.monotonic_time(:nanosecond) - t
      end
      |> Enum.sort()

    {Enum.at(times, 5000), Enum.at(times, 9900)}
  end
end

for arg <- System.argv() do
  n = String.to_integer(arg)
  members = TleMembers.members(n)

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
  epoch = Catalog.Entry.epoch(Catalog.entry(s, 0))

  time =
    CatalogBench.median(fn ->
      Enum.each(1..10_000, fn _ -> Catalog.assess(s, epoch, p) end)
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
        _ -> Catalog.covariance(Catalog.entry(s, i), cp, epoch)
      end
    end)

  keys = for i <- (n - 1)..0//-1, do: Catalog.Index.key(Catalog.Store.id(s.store, i), i)
  index = CatalogBench.median(fn -> Catalog.Index.build(keys, &Catalog.Store.id(s.store, &1)) end)
  iteration = CatalogBench.median(fn -> Enum.reduce(s, 0, fn e, a -> e.record + a end) end)
  memory = for _ <- 1..6, do: CatalogBench.memory(s)

  primary = for i <- 1..10_000, do: Catalog.Store.id(s.store, rem(i * 7919, n))
  aliases = for i <- 1..10_000, do: Catalog.Store.alias_id(s.store, rem(i * 7919, n))

  IO.inspect(%{
    n: n,
    iteration_us: iteration,
    primary_build_us: index,
    row_ns_p50_p99: CatalogBench.lookups(primary, &Catalog.row(s, &1)),
    alias_row_ns_p50_p99:
      CatalogBench.lookups(aliases, fn id ->
        Catalog.Index.lookup(s.aliases, id, &Catalog.Store.alias_id(s.store, &1))
      end),
    raw_us_per_entry: raw / n,
    build_us_per_entry: build_us / n,
    memory: Enum.at(Enum.sort_by(tl(memory), & &1.send_us), 2),
    assessment_us: time / 10_000,
    assumed_us_per_entry: cost / n,
    primary_ns_p50_p99: CatalogBench.lookups(primary, &Catalog.fetch(s, &1)),
    alias_ns_p50_p99: CatalogBench.lookups(aliases, &Catalog.by_alias(s, &1))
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
