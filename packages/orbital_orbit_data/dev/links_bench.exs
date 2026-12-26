# mix run dev/links_bench.exs 100000 500000
Code.require_file("tle_members.exs", __DIR__)
alias Orbital.OrbitData.Catalog
alias Catalog.Links
alias Links.{Edges, Components}

defmodule LinksBench do
  def data(n, stress) do
    for i <- 0..(if(stress, do: n, else: div(n, 2)) - 1), into: <<>> do
      j = rem(i, div(n, 2))
      shard = div(j, 90000)
      id = rem(j, 90000) + 1
      target = if stress and i in [1, 2], do: 1, else: id
      id = if stress and i == 2, do: 1, else: id
      b = if i >= div(n, 2), do: "ABSENT", else: "B_#{shard}"

      span =
        if stress and rem(i, 100) == 0, do: ~s(,"valid":{"from":"2023-01-01T00:00:00Z"}), else: ""

      ~s({"ids":[{"namespace":"A_#{shard}","value":"#{id}"},{"namespace":"#{b}","value":"#{target}"}],"asserted_by":"analyst","source":"test","asserted_on":"2024-01-01"#{span}}\n)
    end
  end

  def decode(""), do: :ok

  def decode(bytes) do
    [line, rest] = :binary.split(bytes, "\n")
    {:ok, _, _, _} = Edges.decode(line)
    decode(rest)
  end

  def time(fun) do
    :erlang.garbage_collect()
    :timer.tc(fun)
  end

  def retained(term) do
    Task.async(fn ->
      :erlang.garbage_collect()
      heap = :erts_debug.flat_size(term) * :erlang.system_info(:wordsize)
      {:binary, bins} = Process.info(self(), :binary)

      {heap + Enum.sum_by(Enum.uniq_by(bins, &elem(&1, 0)), &elem(&1, 1)),
       :erlang.phash2(map_size(term))}
    end)
    |> Task.await(:infinity)
    |> elem(0)
  end
end

for arg <- System.argv() do
  n = String.to_integer(arg)

  members =
    for p <- ["A", "B"],
        {name, bytes, d} <- TleMembers.members(div(n, 2), if(p == "A", do: 0, else: div(n, 2))) do
      {p <> name, bytes, %{d | namespace: String.replace(d.namespace, "SHARD", p)}}
    end

  {:ok, s} = Catalog.ingest(members, source: "benchmark")
  {:ok, t} = Orbital.Ccsds.Epoch.to_tai("2024-01-01T00:00:00Z")

  opts = [
    source: "benchmark",
    window: t,
    policy: %{"representatives" => ["B_0", "B_1", "B_2"]},
    on_record_error: :fail
  ]

  for stress <- [false, true] do
    input = [{"links", LinksBench.data(n, stress)}]

    runs =
      for _ <- 1..3 do
        {us, {:ok, _}} = LinksBench.time(fn -> Links.build(s, input, opts) end)
        us
      end

    total = Enum.at(Enum.sort(runs), 1)
    {decode, :ok} = LinksBench.time(fn -> LinksBench.decode(elem(hd(input), 1)) end)
    {:ok, l} = Links.build(s, input, opts)
    bytes = LinksBench.retained(Map.drop(l, [:snapshot]))
    {read, edges} = LinksBench.time(fn -> Edges.read(s, input, nil) end)

    {comp, c} =
      LinksBench.time(fn -> Components.build(s, edges, l.window, nil, nil, l.policy) end)

    {finish, _} =
      LinksBench.time(fn ->
        dataset =
          Orbital.Artifact.Dataset.collection!(
            %{"kind" => "space_object_crosswalk", "source" => "benchmark", "provenance" => %{}},
            input
          )

        Links.finish(s, edges, c, l.window, nil, opts, dataset)
      end)

    {select, _} = LinksBench.time(fn -> Links.screening(l, [t]) end)

    times =
      for i <- 1..10000 do
        row = rem(i * 7919, n)
        start = System.monotonic_time(:nanosecond)
        Links.component_id(l, row)
        System.monotonic_time(:nanosecond) - start
      end
      |> Enum.sort()

    IO.inspect(%{
      n: n,
      stress: stress,
      bytes: bytes,
      counts: c.counts,
      total: total,
      decode: decode,
      resolve_estimate: read - decode,
      finish: finish,
      runs: runs,
      components: comp,
      selection: select,
      lookup_ns: {Enum.at(times, 5000), Enum.at(times, 9900)}
    })
  end
end
