defmodule Orbital.DataStorage.BudgetTest do
  use ExUnit.Case, async: true
  alias Orbital.DataStorage

  defp row(kind, id, a, b, amount) do
    base = %{
      "kind" => kind,
      "amount" => amount,
      "timing" => if(a == b, do: "instant", else: "interval"),
      "starts_at_s" => a,
      "ends_at_s" => b,
      "evidence" => id
    }

    if kind == "offer",
      do: Map.merge(base, %{"contact_id" => id, "playback_cap" => amount}),
      else: Map.put(base, "source_id", id)
  end

  defp run(rows, opts \\ %{}, policy \\ %{}) do
    contacts = for %{"kind" => "offer", "contact_id" => c} <- rows, do: c

    asset =
      %{
        "coverage" => "supported",
        "starts_at_s" => 0,
        "ends_at_s" => 20,
        "capacity_bit" => 5,
        "initial_lots" => [],
        "contacts" =>
          Enum.map(
            Enum.uniq(contacts),
            &%{"contact_id" => &1, "capacity_kind" => "declared_rate"}
          ),
        "ledger" => rows
      }
      |> Map.merge(opts)

    DataStorage.budget(%{"sat" => asset}, policy)
  end

  test "mid-interval saturation changes the age curve; residence includes undelivered data" do
    rows = [row("generation", "a", 0, 10, 2), row("offer", "pass", 0, 10, 1)]
    b = run(rows)
    s = b["spacecraft"]["sat"]

    assert s["totals"] == %{
             "generated_bit" => 20,
             "delivered_bit" => 10,
             "overflow_bit" => 5,
             "write_rejected_bit" => 0,
             "backlog_bit" => 5,
             "initial_bit" => 0
           }

    assert s["latency"]["mean_s"] == 2.5
    assert s["latency"]["p90_s"] == 4.5
    assert s["peak_at_s"] == 5
    assert s["sources"]["a"]["incomplete_reason"] == "lost"
    # Fill is t on [0,5] and 5 thereafter; pending generation epochs are uniform on [5,10].
    assert 5 * 5 / 2 + 15 * 5 == 10 * s["latency"]["mean_s"] + 5 * (20 - 7.5)
    assert DataStorage.replay(b) == :ok

    assert {:error, _} =
             DataStorage.replay(put_in(b, ["spacecraft", "sat", "latency", "p90_s"], 4))
  end

  test "emptying, bandwidth rejection, censored initial inventory and unused offers" do
    rows = [row("generation", "a", 0, 4, 2), row("offer", "pass", 0, 4, 5)]

    b =
      run(
        rows,
        %{
          "initial_lots" => [%{"volume_bit" => 2, "generated_at_s" => :null}],
          "max_read_bit_s" => 3,
          "max_write_bit_s" => 1
        },
        %{"max_lost_bit" => 0}
      )

    s = b["spacecraft"]["sat"]
    assert s["totals"]["write_rejected_bit"] == 4
    assert s["contacts"]["pass"]["store_empty_bit"] == 6
    assert s["contacts"]["pass"]["rate_limited_bit"] == 8
    assert s["censored_delivered_bit"] == 2
    assert s["latency"]["known_bit"] == 4
    assert b["closure"]["verdict"] == "does_not_close"
  end

  test "instant collection, proportional simultaneous producers, service gap and completion" do
    rows = [
      row("generation", "x", 1, 1, 1),
      row("generation", "y", 1, 1, 3),
      row("offer", "early", 1, 1, 2),
      row("offer", "later", 16, 16, 2)
    ]

    s = run(rows)["spacecraft"]["sat"]
    assert s["contacts"]["early"]["by_source_bit"] == %{"x" => 0.5, "y" => 1.5}
    assert s["sources"]["x"]["product_latency_s"] == 15
    assert s["latency"]["p50_s"] == 0
    assert s["latency"]["p90_s"] == 15

    assert run(Enum.take(rows, 3))["spacecraft"]["sat"]["sources"]["x"]["incomplete_reason"] ==
             "backlog_at_horizon"
  end

  test "seeded integral packet FIFO bounds the continuous delay CDF by packet mass" do
    :rand.seed(:exsss, {91, 724, 1})

    for _ <- 1..40 do
      # Integer rates and a common micro-step let a packet oracle account for every mass unit.
      rates = for _ <- 1..10, do: {:rand.uniform(4) - 1, :rand.uniform(4) - 1}

      rows =
        rates
        |> Enum.with_index()
        |> Enum.flat_map(fn {{g, d}, i} ->
          [row("generation", "source", i, i + 1, g), row("offer", "pass", i, i + 1, d)]
        end)

      s = run(rows)["spacecraft"]["sat"]

      {queue, ages, lost} =
        Enum.reduce(Enum.with_index(rates), {[], [], 0}, fn {{g, d}, i}, acc ->
          Enum.reduce(1..100, acc, fn j, {queue, ages, lost} ->
            t = i + j / 100
            {drained, rest} = Enum.split(queue ++ List.duplicate(t, g), d)
            {next, overflow} = Enum.split(rest, 500)
            {next, Enum.map(drained, &(t - &1)) ++ ages, lost + length(overflow)}
          end)
        end)

      assert_in_delta s["totals"]["overflow_bit"], lost / 100, 1.0e-8
      assert_in_delta s["totals"]["backlog_bit"], length(queue) / 100, 1.0e-8
      assert_in_delta s["totals"]["delivered_bit"], length(ages) / 100, 1.0e-8

      for {key, p} <- [{"p50_s", 0.5}, {"p90_s", 0.9}, {"p99_s", 0.99}], ages != [] do
        q = s["latency"][key]
        assert Enum.count(ages, &(&1 < q - 0.02)) / 100 <= p * length(ages) / 100 + 0.04
        assert Enum.count(ages, &(&1 <= q + 0.02)) / 100 >= p * length(ages) / 100 - 0.04
      end
    end
  end

  test "closure separates missing evidence from definitive SLA violations" do
    bound = %{"max_product_latency_s" => 10}
    gen = row("generation", "p", 1, 1, 1)
    initial = %{"initial_lots" => [%{"volume_bit" => 1, "generated_at_s" => :null}]}

    assert run([gen, row("offer", "c", 3, 3, 2)], initial, bound)["closure"]["verdict"] ==
             "closes"

    assert run([gen, row("offer", "c", 15, 15, 2)], initial, bound)["closure"]["margins"][
             "max_product_latency_s"
           ] == -4

    assert run([gen], %{}, bound)["closure"]["margins"]["max_product_latency_s"] == -9
    assert run([gen], %{"ends_at_s" => 11}, bound)["closure"]["verdict"] == "indeterminate"
    assert run([Map.put(gen, "amount", 6)], %{}, bound)["closure"]["verdict"] == "does_not_close"
    incomplete = %{"coverage" => "indeterminate", "reasons" => ["missing"]}
    example = run([Map.put(gen, "amount", 8), row("offer", "c", 2, 2, 2)])
    assets = Map.put(example["assets"], "unknown", incomplete)

    for {k, v} <- [
          {"max_lost_bit", 1},
          {"max_backlog_bit", 1},
          {"require_link_derived_capacity", true},
          {"max_product_latency_s", 10}
        ] do
      assert DataStorage.budget(assets, %{k => v})["closure"]["verdict"] == "does_not_close"
    end

    assert DataStorage.budget(assets, %{"max_lost_bit" => 10})["closure"]["verdict"] ==
             "indeterminate"
  end

  test "fractional flows empty repeatedly with source-level conservation" do
    :rand.seed(:exsss, {44, 972, 61})

    for _ <- 1..40 do
      rows =
        Enum.flat_map(0..79, fn i ->
          t = i / 10
          id = "p#{i}"
          generated = :rand.uniform() * 4

          [
            row("generation", id, t, t + 0.037, generated),
            row("offer", "pass", t + 0.037, t + 0.09, generated * 2)
          ]
        end)

      r = run(rows)["spacecraft"]["sat"]
      assert r["oldest_known_backlog_age_s"] == :null

      assert Enum.sum(for {_, p} <- r["sources"], do: p["backlog_bit"]) ==
               r["totals"]["backlog_bit"]

      for {_, p} <- r["sources"] do
        assert p["incomplete_reason"] == :null

        assert_in_delta p["generated_bit"],
                        p["delivered_bit"] + p["overflow_bit"] + p["write_rejected_bit"] +
                          p["backlog_bit"],
                        1.0e-12
      end
    end
  end
end
