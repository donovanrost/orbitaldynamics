defmodule Orbital.DataStorage.LedgerTest do
  use ExUnit.Case, async: true
  alias Orbital.DataStorage
  alias Orbital.DataStorage.{FrozenLedger, FrozenLatency}
  alias Orbital.Artifact.Encoding

  defp row(id, a, b, amount, kind \\ "generation") do
    base = %{
      "kind" => kind,
      "starts_at_s" => a,
      "ends_at_s" => b,
      "amount" => amount,
      "timing" => if(a == b, do: "instant", else: "interval"),
      "evidence" => id
    }

    if kind == "generation",
      do: Map.put(base, "source_id", id),
      else: Map.merge(base, %{"contact_id" => id, "playback_cap" => amount})
  end

  defp asset(rows) do
    contacts =
      for %{"contact_id" => id} <- rows,
          uniq: true,
          do: %{"contact_id" => id, "capacity_kind" => "declared_rate"}

    %{
      "coverage" => "supported",
      "starts_at_s" => 0,
      "ends_at_s" => 100,
      "capacity_bit" => 6,
      "initial_lots" => [
        %{"volume_bit" => 2, "generated_at_s" => :null},
        %{"volume_bit" => 2, "generated_at_s" => -1}
      ],
      "contacts" => contacts,
      "ledger" => rows
    }
  end

  defp compare(assets) do
    b = DataStorage.budget(assets)

    {results, pieces} =
      Enum.map_reduce(Enum.sort(assets), [], fn {id, a}, acc ->
        if a["coverage"] == "supported" do
          {r, p} = FrozenLedger.reduce(a)
          {{id, r}, [p | acc]}
        else
          {{id, %{"incomplete_reason" => "unknown_evidence"}}, acc}
        end
      end)

    totals =
      Enum.reduce(results, %{}, fn {_, r}, acc ->
        Map.merge(acc, Map.get(r, "totals", %{}), fn _, x, y -> x + y end)
      end)

    fleet = %{
      b["fleet"]
      | "latency" => FrozenLatency.summary(List.flatten(pieces)),
        "covered_totals" => totals,
        "censored_delivered_bit" =>
          Enum.sum(for {_, r} <- results, do: Map.get(r, "censored_delivered_bit", 0))
    }

    core = Map.delete(%{b | "spacecraft" => Map.new(results), "fleet" => fleet}, "id")
    expected = Map.put(core, "id", "data_budget:" <> Encoding.content_digest(core))

    assert IO.iodata_to_binary(Encoding.canonical_json(b)) ==
             IO.iodata_to_binary(Encoding.canonical_json(expected))

    for {_, %{"totals" => t, "sources" => sources}} <- results do
      for s <- [t | Map.values(sources)] do
        incoming = Map.get(s, "initial_bit", 0) + s["generated_bit"]

        assert_in_delta incoming,
                        s["delivered_bit"] + s["overflow_bit"] + s["write_rejected_bit"] +
                          s["backlog_bit"],
                        max(1, incoming) * 1.0e-12
      end
    end

    b
  end

  test "FIFO hand calculation with a partial lot, a full recorder and simultaneous sources" do
    # At 1 s only two bits fit, one each from x and y. At 2 bit/s the unknown
    # initial pair leaves at 2..3, the pair born at -1 at 3..4 (split at 3.5),
    # then the mixture at 4..5. Known delays are uniform on [4,5] and [3,4].
    a =
      asset([
        row("x", 1, 1, 2),
        row("y", 1, 1, 2),
        row("p", 2, 5, 2, "offer"),
        row("x", 3.5, 3.5, 0)
      ])

    s = compare(%{"s" => a})["spacecraft"]["s"]
    assert s["contacts"]["p"]["by_source_bit"] == %{"initial" => 4, "x" => 1, "y" => 1}
    assert s["peak_at_s"] == 1 and s["peak_bit"] == 6
    assert s["censored_delivered_bit"] == 2 and s["censored_age_lower_bound_bit_s"] == 5

    assert s["latency"] == %{
             "known_bit" => 4,
             "min_s" => 3,
             "max_s" => 5,
             "mean_s" => 4,
             "p50_s" => 4,
             "p90_s" => 4.8,
             "p99_s" => 4.98
           }

    for id <- ["x", "y"] do
      src = s["sources"][id]
      assert src["last_delivery_s"] == 5 and src["incomplete_reason"] == "lost"
      assert src["generated_bit"] == 2 and src["overflow_bit"] == 1 and src["delivered_bit"] == 1
    end
  end

  test "seeded mixed terms, source, contact and fleet reduction order" do
    :rand.seed(:exsss, {155, 77, 456})

    for _ <- 1..120 do
      assets =
        for i <- 1..2, into: %{} do
          rows =
            for j <- 0..11,
                r <- [
                  row("s#{rem(j, 4)}", j, j + 1, Enum.random([0, 1, 3, :rand.uniform() * 7])),
                  row("p#{rem(j, 3)}", j, j + 1, :rand.uniform() * 6, "offer"),
                  row("h", j, j, Enum.random([0, 1, 0.25]))
                  |> Map.put("source_kind", "continuous")
                ],
                do: r

          {"sat#{i}",
           Map.merge(asset(Enum.shuffle(rows)), %{"max_write_bit_s" => 3, "max_read_bit_s" => 4.5})}
        end

      compare(
        Map.put(assets, "unknown", %{"coverage" => "indeterminate", "reasons" => ["missing"]})
      )
    end

    producers = for i <- 1..65, do: row("s#{i}", 0, i, 1 / (i + 3))
    contacts = for i <- 1..65, do: row("p#{i}", i - 1, i, i / 40, "offer")
    compare(%{"s" => asset(producers ++ contacts)})
  end

  test "wide integers and mixed ties" do
    for x <- [Integer.pow(2, 116) + Integer.pow(2, 63) + 1, Integer.pow(2, 65) - 2049] do
      a = asset([row("x", 0, 1, x)])
      compare(%{"s" => %{a | "capacity_bit" => Integer.pow(2, 126), "initial_lots" => []}})
    end

    for n <- [53, 63, 90, 126], offset <- [-3, -1, 0, 1, 3] do
      x = Integer.pow(2, n) + offset
      a = asset([row("x", 1, 1, x), row("p", 2, 2, x * 1.0, "offer")])
      compare(%{"s" => %{a | "capacity_bit" => x, "initial_lots" => []}})
    end
  end

  test "errors in earlier assets and events precede later validation failures" do
    offer = row("p", 1, 2, 1, "offer")
    gen = row("s", 1, 2, 1)

    for {rows, msg} <- [
          {[offer, offer], "overlapping playback allocations"},
          {[Map.put(gen, "source_kind", "invalid")], "invalid source kind"},
          {[gen, Map.put(gen, "source_kind", "continuous")], "conflicting source classifications"}
        ] do
      assert_raise ArgumentError, msg, fn ->
        DataStorage.budget(%{"a" => asset(rows), "b" => %{}})
      end
    end
  end

  test "integer inputs and intermediate totals fail explicitly beyond signed 128 bits" do
    limit = Integer.pow(2, 127)

    for rows <- [[row("s", 1, 1, limit)], [row("s", 1, 1, limit - 1), row("s", 1, 1, 1)]] do
      assert_raise ArgumentError, "ledger integer outside signed 128-bit range", fn ->
        DataStorage.budget(%{"s" => asset(rows)})
      end
    end
  end

  test "large active order is inherited from the full map until it shrinks to a flat map" do
    :rand.seed(:exsss, {22, 4, 99})

    for _ <- 1..10 do
      keys = Enum.shuffle(Enum.to_list(0..99))
      order = Map.values(Map.new(keys, &{&1, &1}))

      Enum.reduce(keys ++ Enum.shuffle(keys), %{}, fn i, m ->
        m = if Map.has_key?(m, i), do: Map.delete(m, i), else: Map.put(m, i, i)

        expected =
          if map_size(m) > 32,
            do: Enum.filter(order, &Map.has_key?(m, &1)),
            else: Enum.sort(Map.keys(m))

        assert Map.values(m) == expected
        m
      end)
    end
  end
end
