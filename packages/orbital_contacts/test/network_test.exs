defmodule Orbital.Contacts.NetworkTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.Network, as: N

  defp limits(nodes, k \\ 5), do: Map.new(nodes, &{&1, %{optical: k, rf: 1}})

  defp flow(source, dest, bits, opts) do
    Map.merge(
      %{
        id: "flow",
        source: source,
        destinations: [dest],
        bits: bits,
        release_s: 0,
        deadline_s: 2000
      },
      Map.new(opts)
    )
  end

  defp edge(a, b, rate, delay), do: N.link(a <> b, a, b, :optical, [{0, 100, rate, delay}])

  # Exercise the sweep independently of geometry and detector arithmetic.
  defp candidate(id, a, b, ceiling, spans, rows) do
    buf = for {s, e} <- spans, into: <<>>, do: <<s::float-native, e::float-native>>

    resolve = fn requested ->
      send(self(), {:resolved, id, requested})

      selected =
        for {s, e, _, _} = row <- rows,
            Enum.any?(requested, fn {x, y} -> x <= s and e <= y end),
            do: row

      {_, _, _, _, x, y} = N.link(id, a, b, :optical, selected)
      {x, y}
    end

    {id, a, b, :optical, {buf, ceiling * 1.0, 0.0}, resolve}
  end

  test "equal keys, touching support, held score drops and a skipped tail" do
    a =
      candidate("a", "u", "v", 10, [{0, 1}, {1, 20}], [
        {0, 1, 10, 2},
        {1, 10, 10, 3},
        {10, 20, 2, 4}
      ])

    b = N.link("b", "u", "w", :optical, [{0, 20, 10, 1}])
    c = candidate("c", "v", "w", 8, [{2, 9}, {12, 20}, {21, 22}], [{2, 9, 8, 2}, {12, 20, 8, 3}])
    rf = N.link("rf", "w", "g", :rf, [{0, 40, 100, 1}])
    links = [c, b, a, rf]
    caps = limits(~w(u v w g), 1)
    plan = N.assign(links, caps, acquisition_s: 2)
    assert_received {:resolved, "a", [{+0.0, 1.0}, {1.0, 20.0}]}
    refute_received {:resolved, "c", _}
    assert N.segments(plan, "a") == [{2.0, 10.0, 10.0, 3.0}]
    assert N.segments(plan, "b") == [{12.0, 20.0, 10.0, 1.0}]
    assert N.chain(plan, ~w(v w g), "rf", 12, 1).status == :unassigned
    assert_received {:resolved, "c", [{21.0, 22.0}]}
    assert_received {:resolved, "c", [{12.0, 20.0}]}
    assert N.chain(plan, ~w(v w g), "rf", 20, 1).status == :missing_service
    eager = N.assign(Enum.map(links, &N.resolve/1), caps, acquisition_s: 2)
    assert Enum.to_list(N.timeline(plan)) == Enum.to_list(N.timeline(eager))
  end

  test "late demand installs the current rate, future gap, and later service" do
    incumbent = N.link("a", "u", "v", :optical, [{0, 5, 12, 1}])

    other =
      candidate("b", "u", "w", 10, [{1, 30}], [
        {1, 4, 10, 2},
        {4, 9, 5, 3},
        {11, 20, 2, 4},
        {20, 30, 10, 5}
      ])

    caps = limits(~w(u v w), 1)
    plan = N.assign([incumbent, other], caps, acquisition_s: 1)

    assert N.segments(plan, "b") == [
             {6.0, 9.0, 5.0, 3.0},
             {12.0, 20.0, 2.0, 4.0},
             {20.0, 30.0, 10.0, 5.0}
           ]
  end

  test "duplex pool, independent radio, strict bonus, late acquisition and preemption" do
    links = [
      N.link("x", "a", "b", :optical, [{0, 40, 6, 1}], [{0, 40, 4, 1}]),
      N.link("y", "a", "c", :optical, [{3, 6, 11, 1}, {6, 15, 15, 1}]),
      N.link("z", "a", "g", :rf, [{0, 40, 8, 1}]),
      N.link("short", "a", "d", :optical, [{1, 3, 100, 0}])
    ]

    caps = limits(~w(a b c d g), 1)
    p = N.assign(links, caps, acquisition_s: 2, bonus_ratio: 0.1, switch_penalty_bps: 1)
    assert N.segments(p, "x") == [{2.0, 6.0, 6.0, 1.0}, {17.0, 40.0, 6.0, 1.0}]
    assert N.segments(p, "x", :ba) == [{2.0, 6.0, 4.0, 1.0}, {17.0, 40.0, 4.0, 1.0}]
    assert N.segments(p, "y") == [{8.0, 15.0, 15.0, 1.0}]
    assert N.segments(p, "short") == []
    assert N.segments(p, "z") == [{0.0, 40.0, 8.0, 1.0}]
    assert Enum.any?(N.timeline(p), &(&1.cause == :preempted and &1.time_s == 6))
    occupancy(p, caps)
    fixed = N.assign(links, caps, fixed: [{"c", "a"}])
    assert N.segments(fixed, "x") == []
    assert length(N.segments(fixed, "y")) == 2
    assert N.segments(fixed, "z") != []
    assert N.segments(N.assign(links, caps, weights: %{"x" => 20}), "y") == []
  end

  defp occupancy(plan, caps) do
    counts =
      Enum.reduce(N.timeline(plan), %{}, fn e, acc ->
        delta = Map.fetch!(%{make: 1, break: -1, acquired: 0}, e.event)

        Enum.reduce([e.a, e.b], acc, fn node, m ->
          key = {node, e.kind}
          n = Map.get(m, key, 0) + delta
          assert n >= 0 and n <= caps[node][e.kind]
          Map.put(m, key, n)
        end)
      end)

    assert Enum.all?(counts, fn {_, n} -> n == 0 end)
  end

  test "six-node ring, exact threshold-specific suffix and half-open snapshots" do
    nodes = ~w(a b c d e f)

    links =
      for {a, b} <- Enum.zip(nodes, tl(nodes) ++ ["a"]),
          do: N.link(a <> b, a, b, :optical, [{0, 10, 10, 1}], [{0, 10, 10, 1}])

    p = N.assign(links, limits(nodes, 2))
    result = N.snapshots(p, [0, 9, 10], ["a"], processing_s: 0.5)

    for {node, i} <- Enum.with_index(nodes) do
      h = min(i, 6 - i)
      assert N.at(result, 1, node).latency_s == h * 1.5
      assert N.at(result, 0, node).hops == h
    end

    assert is_nil(N.at(result, 2, "c"))

    links = [
      edge("a", "b", 2, 1),
      edge("b", "g", 3, 1),
      edge("b", "c", 8, 4),
      edge("c", "g", 8, 4)
    ]

    p = N.assign(links, limits(~w(a b c g)))
    assert N.path(p, 0, "a", ["g"], metric: :widest).link_ids == ~w(ab bg)
    assert N.path(p, 0, "b", ["g"], metric: :widest).link_ids == ~w(bc cg)
  end

  test "CCSDS 734.3-B-1 figures 3-2 to 3-4, forward contacts with explicit light times" do
    # The published range table omits contacts 3 and 7. Arrival times below
    # are derived, adding one second for the last 1000-byte transmission.
    links =
      for {id, a, b, s, light} <- [
            {"1", "A", "B", 1000, 1},
            {"5", "A", "C", 1100, 30},
            {"9", "B", "D", 1400, 120},
            {"11", "C", "D", 1500, 90}
          ],
          do: N.link(id, a, b, :optical, [{s, s + 100, 8000, light}])

    p = N.assign(links, limits(~w(A B C D)))

    for {release, arrival, route} <- [{1000, 1521, ~w(1 9)}, {1100, 1591, ~w(5 11)}] do
      [r] = N.deliver(p, [flow("A", "D", 8000, release_s: release)])
      assert r.last_arrival_s == arrival
      assert Enum.map(hd(r.bundles).hops, & &1.contact_id) == route
    end
  end

  test "book only successful paths, span rate boundaries, use earlier gaps and a final remainder" do
    p =
      N.assign(
        [
          N.link("ab", "a", "b", :optical, [{0, 2, 2, 0}, {2, 5, 4, 0}, {6, 7, 1, 0}]),
          N.link("bg", "b", "g", :rf, [{4, 6, 10, 0}])
        ],
        limits(~w(a b g))
      )

    flows = [
      flow("a", "g", 8, id: "b", priority: 1),
      flow("a", "b", 9, id: "c", bundle_bits: 4),
      flow("a", "g", 8, id: "a", priority: 2, deadline_s: 4)
    ]

    [a, b, c] = N.deliver(p, flows)
    assert a.delivered_bits == 0
    assert b.last_arrival_s == 4.8
    assert c.delivered_bits == 9
    assert c.first_arrival_s == 4
    assert c.last_arrival_s == 7
    assert c.mean_latency_s == (4 * 4 + 4 * 5 + 7) / 9
    [small] = N.deliver(p, [flow("a", "b", 18, bundle_bits: 17)])
    assert small.delivered_bits == 1 and is_nil(small.completion_latency_s)
    p = N.assign([edge("a", "b", 1, 2), edge("b", "c", 1, 0)], limits(~w(a b c)))
    [_, early] = N.deliver(p, [flow("a", "c", 2, id: "1"), flow("b", "c", 3, id: "2")])
    assert early.last_arrival_s == 3
  end

  test "enumerated paths check both snapshot metrics and scheduled arrivals with booking" do
    :rand.seed(:exsss, {23, 9, 4})
    nodes = ~w(a b c d e)

    for _ <- 1..35 do
      edges =
        for a <- nodes, b <- nodes, a != b, :rand.uniform() < 0.42 do
          {a, b, :rand.uniform(5), :rand.uniform(6), :rand.uniform(10) - 1}
        end

      links = for {a, b, r, d, s} <- edges, do: N.link(a <> b, a, b, :optical, [{s, 30, r, d}])
      caps = limits(nodes, 10)
      p = N.assign(links, caps)
      occupancy(p, caps)
      paths = paths(edges, "a", "e", ["a"])
      l = N.path(p, 10, "a", ["e"], processing_s: 1)
      w = N.path(p, 10, "a", ["e"], processing_s: 1, metric: :widest)

      metrics =
        for path <- paths,
            do: {-Enum.min(Enum.map(path, &elem(&1, 2))), Enum.sum_by(path, &(elem(&1, 3) + 1))}

      assert (l && l.latency_s) == Enum.min(Enum.map(metrics, &elem(&1, 1)), fn -> nil end)
      assert (w && {-w.bottleneck_bps, w.latency_s}) == Enum.min(metrics, fn -> nil end)

      results =
        N.deliver(p, [flow("a", "e", 3, id: "1"), flow("a", "e", 3, id: "2")], processing_s: 1)

      Enum.reduce(results, %{}, fn res, busy ->
        best =
          paths
          |> Enum.map(&arrival(&1, busy, 0))
          |> Enum.reject(&is_nil/1)
          |> Enum.min(fn -> nil end)

        if best do
          assert_in_delta res.last_arrival_s, best, 1.0e-10

          Enum.reduce(hd(res.bundles).hops, busy, fn h, m ->
            Map.put(m, h.contact_id, {h.start_s, h.end_s})
          end)
        else
          assert res.delivered_bits == 0
          busy
        end
      end)
    end
  end

  defp paths(_, v, v, _), do: [[]]

  defp paths(edges, u, v, seen) do
    for {a, b, _, _, _} = e <- edges,
        a == u,
        b not in seen,
        tail <- paths(edges, b, v, [b | seen]),
        do: [e | tail]
  end

  defp arrival([], _, t), do: t

  defp arrival([{a, b, r, d, s} | rest], busy, t) do
    start = max(t, s)

    start =
      case busy[a <> b] do
        {x, y} when start < y and start + 3 / r > x -> y
        _ -> start
      end

    if start + 3 / r <= 30, do: arrival(rest, busy, start + 3 / r + d + 1)
  end

  test "the greedy gap to enumerated matching is measurable" do
    edges = [{"a", "b", 6}, {"b", "c", 10}, {"c", "d", 6}]
    links = for {a, b, r} <- edges, do: edge(a, b, r, 0)
    p = N.assign(links, limits(~w(a b c d), 1))

    greedy =
      Enum.sum_by(edges, fn {a, b, r} -> if N.segments(p, a <> b) == [], do: 0, else: r end)

    sets = Enum.reduce(edges, [[]], fn e, sets -> sets ++ Enum.map(sets, &[e | &1]) end)

    scores =
      for set <- sets,
          ids = Enum.flat_map(set, fn {a, b, _} -> [a, b] end),
          Enum.uniq(ids) == ids,
          do: Enum.sum_by(set, &elem(&1, 2))

    assert Enum.max(scores) - greedy == 2
  end

  test "a named chain distinguishes missing service, denied terminals and insufficient volume" do
    alias Orbital.Contacts.ContactPlanning.{LinkCapacity, RelayDataPath}
    links = [edge("a", "b", 1, 1), N.link("down", "b", "g", :rf, [{0, 100, 1, 1}])]
    caps = limits(~w(a b g))
    plan = N.assign(links, caps)
    blocked = N.assign(links, caps, fixed: [])

    route = %{
      source_spacecraft_id: "a",
      relay_chain_spacecraft_ids: ["b"],
      ground_station_id: "g",
      ground_downlink_contact_id: "down",
      release_s: 0,
      bits: 10,
      latency_limit_s: 20,
      latency_s: 1,
      latency_status: "within_limit",
      risk_status: "nominal"
    }

    assert_raise ArgumentError, fn -> LinkCapacity.relay_data_path_summary([route]) end

    assert_raise ArgumentError, fn ->
      LinkCapacity.relay_data_path_summary([Map.delete(route, :bits)], network: plan)
    end

    for {p, r, status, ids} <- [
          {blocked, route, "unassigned", []},
          {plan, %{route | bits: 75}, "insufficient_capacity", ["ab"]},
          {plan, %{route | ground_downlink_contact_id: "other"}, "missing_service", ["ab"]},
          {plan, route, "delivered", ["ab", "down"]}
        ] do
      summary = LinkCapacity.relay_data_path_summary([r], network: p)
      [row] = summary["rows"]
      assert row["delivery_status"] == status
      assert row["risk_status"] == "high"
      assert row["hop_contact_ids"] == ids
      assert RelayDataPath.replay([row], source: summary["source"]) == summary
      assert {:ok, _} = Orbital.Artifact.Catalog.validate(summary)
      bad = put_in(summary, ["rows", Access.at(0), "delivered_bits"], 123)
      assert {:error, _} = Orbital.Artifact.Catalog.validate(bad)

      if status == "delivered" do
        assert row["latency_s"] == 22 and row["latency_status"] == "exceeds_limit"
      else
        refute Map.has_key?(row, "latency_s")
      end
    end
  end

  test "later contacts can overtake earlier ones and deadlines include processing" do
    p =
      N.assign([N.link("b", "x", "y", :optical, [{0, 2, 1, 50}, {2, 5, 1, 1}])], limits(~w(x y)))

    [r] = N.deliver(p, [flow("x", "y", 1, deadline_s: 5)], processing_s: 1)
    assert r.last_arrival_s == 5
    assert hd(hd(r.bundles).hops).start_s == 2
    [late] = N.deliver(p, [flow("x", "y", 1, deadline_s: 4)], processing_s: 1)
    assert late.delivered_bits == 0
  end
end
