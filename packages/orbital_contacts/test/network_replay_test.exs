defmodule Orbital.Contacts.NetworkReplayTest do
  use ExUnit.Case, async: true
  alias Orbital.Contacts.Network, as: N
  alias Orbital.Contacts.NetworkCase

  test "contested service, release order and final remainder" do
    {_, requests} = input = NetworkCase.input()

    for lazy <- [true, false] do
      {p, flows} = NetworkCase.build(input, lazy)
      assert N.segments(p, "ab") == [{1.0, 4.0, 4.0, 0.25}]
      assert N.segments(p, "ab", :ba) == [{1.0, 4.0, 2.0, 0.5}]
      assert N.segments(p, "ac") == [{5.0, 9.0, 8.0, 0.25}]
      assert N.segments(p, "ad") == [] and N.segments(p, "dc") == []
      assert Enum.any?(N.timeline(p), &match?(%{time_s: 4.0, id: "ab", cause: :preempted}, &1))

      for {t, short, wide} <- [
            {1, ~w(ab bg), ~w(ab bg)},
            {2, ~w(ag), ~w(ab bg)},
            {3, ~w(ab bg), ~w(ab bg)},
            {4, nil, nil},
            {5, ~w(ac cg), ~w(ac cg)},
            {9, nil, nil}
          ] do
        assert N.path(p, t, "a", ["g"])[:link_ids] == short
        assert N.path(p, t, "a", ["g"], metric: :widest)[:link_ids] == wide
      end

      results = N.deliver(p, flows)
      assert Enum.map(results, & &1.id) == ~w(x y a b z)

      for ["flow", id, _, _, _, _, _, bits, last] <- requests do
        row = Enum.find(results, &(&1.id == id))
        assert row.delivered_bits == String.to_integer(bits)
        assert (row.last_arrival_s || -1) == NetworkCase.number(last)
      end

      assert Enum.map(results, fn r -> Enum.map(r.bundles, & &1.bits) end) == [
               [2, 2],
               [],
               [8],
               [2],
               []
             ]

      bundles =
        for result <- results, bundle <- result.bundles do
          {result.id, bundle.bits,
           Enum.map(
             bundle.hops,
             &{&1.contact_id, &1.from, &1.to, &1.start_s, &1.end_s, &1.arrival_s}
           )}
        end

      expected =
        for ["bundle", id, bits, i, s, e, j, t, u] <- requests do
          hops =
            for {link, a, b} <- [{i, s, e}, {j, t, u}] do
              {link, String.first(link), String.last(link), NetworkCase.number(a),
               NetworkCase.number(b), NetworkCase.number(b) + 0.25}
            end

          {id, String.to_integer(bits), hops}
        end

      assert bundles === expected

      for ["residual", id, x, y] <- requests,
          {dir, bits, source} <- [{:ab, x, String.first(id)}, {:ba, y, String.last(id)}] do
        volume = Enum.sum(for {s, e, r, _} <- N.segments(p, id, dir), do: (e - s) * r)
        used = Enum.sum(for {_, b, hops} <- bundles, {^id, ^source, _, _, _, _} <- hops, do: b)
        assert volume - used == String.to_integer(bits)
      end

      assert N.chain(p, ~w(a b g), "bg", 1, 4).status == :delivered
      assert N.chain(p, ~w(a d g), "bg", 1, 4).status == :unassigned
      assert N.chain(p, ~w(a b g), "bg", 1, 20).status == :insufficient_capacity
      assert N.chain(p, ~w(a b g), "bg", 9, 4).status == :missing_service
    end
  end

  test "frozen network evidence across changes, classes and directional rates" do
    corpus =
      for i <- 1..32 do
        nodes = ~w(a b c d g)

        links =
          for {a, j} <- Enum.with_index(nodes), {b, k} <- Enum.with_index(nodes), a < b do
            seed = i * 17 + j * 7 + k * 13

            rows =
              for t <- 0..12//2,
                  rem(seed + t, 5) != 0,
                  do: {t, t + 2, 1 + rem(seed * t + j, 8), rem(seed, 4) / 4}

            N.link(a <> b, a, b, :optical, rows, [{0, 7, 1 + rem(seed, 6), 0.5}])
          end

        caps = Map.new(nodes, &{&1, %{optical: 1 + rem(i, 2), gateway: 1}})

        p =
          N.assign(links, caps,
            classes: %{"ag" => {:gateway, :gateway}},
            acquisition_s: rem(i, 3),
            bonus_bps: rem(i, 4)
          )

        snapshots =
          for metric <- [:latency, :widest] do
            data = N.snapshots(p, 0..14, ["g"], metric: metric).data

            for <<a::64-native, b::64-native, c::32-native, d::32-native, e::32-native,
                  f::32-native <- data>>,
                into: <<>>,
                do: <<a::64, b::64, c::32, d::32, e::32, f::32>>
          end

        {Enum.to_list(N.timeline(p)),
         for({id, _, _, _, _, _} <- links, d <- [:ab, :ba], do: N.segments(p, id, d)), snapshots,
         N.path(p, 6, "a", ["g"]), N.chain(p, ~w(a b g), "bg", 1, 2),
         N.deliver(p, [
           %{
             id: "f",
             source: "a",
             destinations: ["g"],
             release_s: 0,
             bits: 11,
             bundle_bits: 4,
             deadline_s: 13
           }
         ])}
      end

    digest =
      :crypto.hash(:sha256, :erlang.term_to_binary(corpus, [:deterministic])) |> Base.encode16()

    assert digest == "7AAF7BE6AD2361C8542336A1C471F641FEEA5EA38975EE402F4688E486CC728B"
  end

  test "baseline staged requests, RF policy, priority and chain evidence" do
    corpus =
      for delay <- [0, 0.25, 1], cost <- [0, 0.5, 2] do
        {p, flows} =
          NetworkCase.build(
            NetworkCase.input(),
            true,
            [rf_acquisition_s: delay, bonus_ratio: cost / 4, switch_penalty_bps: cost],
            true
          )

        requests = Process.delete(:spans)

        routes =
          for metric <- [:latency, :widest] do
            opts = [metric: metric, processing_s: 0.25]
            snapshots = N.snapshots(p, 0..10, ["d", "g"], opts)

            for t <- 0..10,
                source <- ~w(a b c d g),
                do: {N.at(snapshots, t, source), N.path(p, t, source, ["d", "g"], opts)}
          end

        chains =
          for {relay, t, bits} <- [{"b", 1, 4}, {"d", 1, 4}, {"b", 1, 20}, {"b", 9, 4}],
              do: N.chain(p, ["a", relay, "g"], "bg", t, bits, 0.25)

        {requests, Enum.to_list(N.timeline(p)), routes, chains,
         N.deliver(p, flows, processing_s: 0.25)}
      end

    digest =
      :crypto.hash(:sha256, :erlang.term_to_binary(corpus, [:deterministic])) |> Base.encode16()

    assert digest == "64303B224A75796E7249AFF0293D399DB2DA8D8B74E6E8D9EAB4E52FDC692411"
  end
end
