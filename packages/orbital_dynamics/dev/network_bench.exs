Code.require_file("ground_support.exs", __DIR__)

defmodule NetworkBench do
  alias Orbital.Contacts.Network, as: N
  alias Orbital.Events.Crosslink, as: C
  alias CrosslinkExample, as: E
  import OpticalBench, only: [timed: 2]

  defp digest(value) do
    ctx = Process.get(:digest) || :crypto.hash_init(:sha256)

    Process.put(
      :digest,
      :crypto.hash_update(ctx, :erlang.term_to_binary(value, [:deterministic]))
    )
  end

  def run(size, k, fixed, ground) do
    {planes, slots, days, range} =
      case size do
        100 -> {10, 10, 1, 6500}
        1000 -> {40, 25, 1, 2000}
        6 -> {3, 2, 365, 6500}
      end

    span = days * 86400
    stats = :counters.new(10, [:write_concurrency])

    collect = fn {screen, refine, columns, rows, windows} ->
      for {i, v} <- [{1, screen}, {2, refine}, {3, columns}, {4, rows}, {5, windows}, {6, 1}],
          do: :counters.add(stats, i, v)
    end

    resolved = fn {gather, budget, rows, windows} ->
      for {i, v} <- [{7, budget}, {8, gather}, {9, rows}, {10, windows}],
          do: :counters.add(stats, i, v)
    end

    batch = fn {n, ticks} ->
      Process.put(:batches, Map.update(Process.get(:batches, %{}), n, 1, &(&1 + 1)))
      Process.put(:resolution, Process.get(:resolution, 0) + ticks)
      if n == 1 or k == 1, do: Process.put(:serial, Process.get(:serial, 0) + ticks)
    end

    model = OpticalBench.model(false)
    sky = timed("sky", fn -> E.sky(days) end)
    geometry = C.new!(height: 80, maximum: range)

    funcs =
      for i <- 0..(planes - 1), j <- 0..(slots - 1), into: %{} do
        {"s#{i * slots + j}",
         E.orbit(
           0.93,
           (j + if(size == 1000, do: 2, else: 1) * i / planes) * 2 * :math.pi() / slots,
           i * 2 * :math.pi() / planes
         )}
      end

    pairs =
      if fixed do
        for p <- 0..(planes - 1), j <- 0..(slots - 1), {dp, dj} <- [{1, 0}, {0, 1}] do
          {"s#{p * slots + j}", "s#{rem(p + dp, planes) * slots + rem(j + dj, slots)}"}
        end
      end

    chunks =
      for day <- 0..(days - 1)//5 do
        tracks =
          timed("tracks", fn ->
            for {id, f} <- funcs, into: %{} do
              buf =
                for t <- (day * 86400)..min((day + 5) * 86400, span)//10, into: <<>> do
                  {_, x, y, z, u, v, w} = f.(t)

                  <<t::float-native, x::float-native, y::float-native, z::float-native,
                    u::float-native, v::float-native, w::float-native>>
                end

              {id, C.track(buf)}
            end
          end)

        ground_links =
          if ground do
            timed("station setup and discovery", fn -> GroundBench.gateways(tracks, sky, k) end)
          else
            []
          end

        ground_links ++
          timed("scan+budget", fn ->
            candidates =
              C.fleet(geometry, tracks, sky,
                defer: true,
                pairs: pairs,
                concurrency: k,
                columns: N.columns(model),
                observe: collect
              )
              |> N.optical(model, observe: resolved)

            if days > 1 do
              OpticalBench.run(candidates, k, &N.resolve/1)
            else
              Enum.to_list(candidates)
            end
          end)
      end

    links =
      case chunks do
        [links] ->
          links

        _ ->
          chunks
          |> List.flatten()
          |> Enum.group_by(&elem(&1, 0))
          |> Enum.map(fn {id, rows} ->
            {_, a, b, kind, _, _} = hd(rows)

            merge = fn d ->
              for c <- 0..3 do
                IO.iodata_to_binary(for r <- rows, do: elem(elem(r, d), c))
              end
              |> List.to_tuple()
            end

            {id, a, b, kind, merge.(4), merge.(5)}
          end)
      end

    gateways = for i <- 0..min(div(size, 3) - 1, 9), do: "g#{i}"

    rf =
      for {g, i} <- Enum.with_index(gateways) do
        rows = for t <- 0..(span - 1)//600, do: {t, t + 400, 1.0e8, 0.005}
        N.link("down#{i}", "s#{i}", g, :rf, rows)
      end

    limits = Map.new(Map.keys(funcs) ++ gateways, &{&1, %{optical: 4, rf: 1}})
    IO.inspect(length(links), label: "optical pairs")

    plan =
      timed("assignment", fn ->
        N.assign(links ++ rf, limits,
          concurrency: k,
          observe: batch,
          fixed: pairs,
          acquisition_s: 5
        )
      end)

    if ground do
      bits =
        for {id, _, "g" <> _, :optical} <- Tuple.to_list(plan.links),
            {a, b, r, _} <- N.segments(plan, id),
            reduce: 0.0 do
          sum -> sum + (b - a) * r
        end

      IO.inspect(bits, label: "assigned optical gateway bits")
    end

    IO.inspect({plan.segment_count, plan.event_count}, label: "assigned segments / events")

    seconds = fn ticks -> System.convert_time_unit(ticks, :native, :microsecond) / 1.0e6 end

    IO.inspect(
      for(
        i <- 1..10,
        do:
          if(i in [1, 2, 3, 7, 8],
            do: seconds.(:counters.get(stats, i)),
            else: :counters.get(stats, i)
          )
      ),
      label: "screen refine pack rows windows pairs budget gather resolved_rows resolved_windows"
    )

    IO.inspect(Process.get(:batches, %{}), label: "batches")

    IO.inspect({seconds.(Process.get(:resolution, 0)), seconds.(Process.get(:serial, 0))},
      label: "resolution wall / serial"
    )

    makes = Enum.count(N.timeline(plan), &(&1.event == :make and &1.kind == :optical))

    IO.inspect(
      {makes, :counters.get(stats, 10) / max(1, makes),
       :counters.get(stats, 10) / max(1, :counters.get(stats, 5))},
      label: "optical makes / windows per make / fraction"
    )

    for metric <- [:latency, :widest] do
      timed(metric, fn ->
        bytes =
          for day <- 0..(days - 1), reduce: 0 do
            total ->
              start = day * 86400

              result =
                N.snapshots(plan, start..(start + 86399)//10, gateways,
                  metric: metric,
                  sources: Map.keys(funcs),
                  processing_s: 0.001
                )

              {us, _} =
                :timer.tc(fn ->
                  digest(:crypto.hash(:sha256, result.data))

                  for offset <- 0..(result.count - 1)//128 do
                    digest(
                      for i <- offset..min(offset + 127, result.count - 1),
                          source <- Map.keys(funcs),
                          do: N.at(result, i, source)
                    )
                  end
                end)

              Process.put(:hash_time, Process.get(:hash_time, 0) + us)
              total + byte_size(result.data)
          end

        IO.inspect(bytes, label: "bytes")
      end)

      IO.inspect(Process.delete(:hash_time) / 1.0e6, label: "subtract digest")
      :erlang.garbage_collect()
    end

    flows =
      for i <- 0..99 do
        t = div(i * span, 100)

        %{
          id: "f#{i}",
          source: "s#{rem(i * 31, size)}",
          destinations: gateways,
          release_s: t,
          deadline_s: min(t + 3600, span),
          bits: 1_000_000,
          bundle_bits: 500_000
        }
      end

    rows = timed("delivery", fn -> N.deliver(plan, flows, processing_s: 0.001) end)
    digest(rows)
    digest(plan.links)
    N.timeline(plan) |> Stream.chunk_every(1024) |> Enum.each(&digest/1)

    for {id, _, _, _} <- Tuple.to_list(plan.links),
        dir <- [:ab, :ba],
        do: digest(N.segments(plan, id, dir))

    for i <- 1..min(size - 1, 64), t <- [0, span] do
      digest(N.chain(plan, ["s#{i}", "s0", "g0"], "down0", t, 1))
    end

    digest(N.chain(plan, ["s0", "g0"], "down0", 0, 1))
    IO.puts(Base.encode16(:crypto.hash_final(Process.get(:digest))))
    IO.inspect({length(rows), Enum.sum_by(rows, & &1.delivered_bits)}, label: "flows / bits")
  end
end

[size, k | opts] = System.argv()

NetworkBench.run(
  String.to_integer(size),
  String.to_integer(k),
  opts == ["fixed"],
  opts == ["ground"] and size == "100"
)
