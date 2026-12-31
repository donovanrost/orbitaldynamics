defmodule Orbital.MissionAnalysis.SharedDemandParityTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Scheduling.SharedDemand

  defp rows(n, count) do
    for i <- 1..n do
      start = i * 3

      %{
        "id" => "w#{i}",
        "asset" => "a",
        "site" => "s#{rem(i, count)}",
        "start_s" => start,
        "end_s" => start + 2,
        credit: if(rem(i, 3) == 0, do: 2.0, else: 2),
        costs: %{"x" => 0.1, "y" => 1}
      }
    end
  end

  defp corpus(engine) do
    for {n, count} <- [{12, 2}, {13, 2}, {16, 8}, {18, 9}, {128, 1}, {129, 1}, {512, 3}] do
      sites = Map.new(0..(count - 1), &{"s#{&1}", %{"demand_s" => 3, "priority" => &1 + 1}})
      windows = rows(n, count)
      balances = %{"a" => %{"x" => 0.3, "y" => 3}}

      {engine.plan!(windows, sites, 1, 2, 1),
       engine.capture_route(windows, sites, 1, 2, 1, balances),
       engine.select_groups([windows], n, sites, 1, 2, 1, fn path ->
         send(self(), {:path, path})
       end)
       |> Enum.sort(),
       receive do
         {:path, path} -> path
       end}
    end
  end

  test "ordered proposals and public reports match the original schedule" do
    actual = corpus(SharedDemand)

    digest =
      :crypto.hash(:sha256, :erlang.term_to_binary(actual, [:deterministic])) |> Base.encode16()

    assert digest == "9522B03671E590E7F424E3B7B334977C8AEC18491F6EEDF3FC4B2A03E6981ACD"
  end

  alias Orbital.MissionAnalysis.OpportunityPartitions, as: Partitions

  defp partition(fun) do
    budget = %{workers: 2, opportunity_spool_bytes: 1_000_000, retained_bytes: 1_000_000}
    opts = %{sites: %{"s" => %{"demand_s" => 3, "priority" => 1}}, workers: 2, site_change_s: 0}
    request = %{id: "r", subject: %{id: "s"}, duration_s: 2}

    Partitions.with_directory(budget, opts, fn directory ->
      store = Partitions.new(directory, budget, [request], opts)

      store =
        Enum.reduce(~w(a b c d), store, fn id, acc ->
          window = %{
            "id" => id,
            "asset_id" => id,
            "request_id" => "r",
            "starts_at_s" => 0,
            "ends_at_s" => 2
          }

          row = %{"request_id" => "r", "asset_id" => id, "opportunities" => [window]}
          Partitions.append(acc, id, [row], %{{id, "r"} => {:value, :session}})
        end)

      fun.(store, opts, %{"r" => request})
    end)
  end

  test "actual durations control the next proposal" do
    assert partition(fn store, opts, requests ->
             SharedDemand.fold_routes(store, nil, opts, 0, requests, [], fn rows, _, seen ->
               {:ok, seen ++ Enum.map(rows, & &1["id"]),
                Enum.map(rows, &%{&1 | "ends_at_s" => 1})}
             end)
           end) == ~w(a b c)
  end

  test "a unit difference survives large integral products" do
    for n <- [100_000_000, 100_000_000_000] do
      sites = %{
        "a" => %{"demand_s" => n, "priority" => n - 1},
        "b" => %{"demand_s" => n, "priority" => n},
        "c" => %{"demand_s" => 1, "priority" => 1}
      }

      windows =
        for {id, a, b} <- [{"a", 0, n}, {"b", 0, n - 1}, {"c", n - 1, n}] do
          %{"id" => id, "site" => id, "asset" => "sat", "start_s" => a, "end_s" => b}
        end

      assert SharedDemand.plan!(windows, sites, 0)["selected"] == ~w(b c)
    end
  end

  alias Orbital.MissionAnalysis.Scheduling.SharedDemand.{Native, Scalar}

  test "exact and bounded routes replay the scalar recurrence" do
    :rand.seed(:exsss, {19, 57, 103})

    for n <- [13, 16, 64, 128, 129, 200], count <- [1, 4, 8, 9], _ <- 1..3 do
      windows =
        for row <- rows(n, count) do
          start = :rand.uniform(n * 2)
          credit = Enum.random([1, 1.0, 0.25, 2, 2.0, 3.5])
          %{row | "start_s" => start, "end_s" => start + 1, credit: credit}
        end

      sites =
        Map.new(0..(count - 1), fn i ->
          {"s#{i}",
           %{"priority" => Enum.random([1, 2.0, 3]), "demand_s" => Enum.random([3, 4.0, 11])}}
        end)

      ledger = Map.new(sites, fn {id, s} -> {id, s["demand_s"]} end)
      gaps = {1, 2}
      path = Scalar.route(windows, ledger, sites, gaps)
      {actual, left, 0, _} = Native.route(windows, ledger, sites, gaps)
      assert actual === path
      assert left === Scalar.debit(ledger, path)

      assert Enum.all?(Enum.chunk_every(actual, 2, 1, :discard), fn [a, b] ->
               a["end_s"] + if(a["site"] == b["site"], do: 1, else: 2) <= b["start_s"]
             end)
    end
  end

  test "label identity, updates at capacity, and fallback reasons" do
    sites =
      Map.new(0..8, &{"s#{&1}", %{"priority" => 1, "demand_s" => if(&1 == 8, do: 10, else: 1)}})

    ledger = Map.new(sites, fn {id, s} -> {id, s["demand_s"]} end)

    run = fn input, reason ->
      {actual, _, 0, {method, _, _}} = Native.route(input, ledger, sites, {0, 0})
      assert method == reason
      assert actual === Scalar.route(input, ledger, sites, {0, 0})
    end

    base = Enum.map(rows(16, 8), &%{&1 | credit: 1})
    tail = Enum.drop(rows(18, 9), 16) |> Enum.map(&%{&1 | "site" => "s8"})
    run.(base ++ tail, :exact)
    run.(List.update_at(base, 0, &%{&1 | credit: 1.0}) ++ tail, :label_limit)
    run.(rows(54, 9), :site_limit)
    run.(rows(128, 1), :exact)
    run.(rows(129, 1), :row_limit)
    idle = Map.put(ledger, "s8", 0)

    assert {_, _, 0, {:exact, _, _}} =
             Native.route(rows(128, 1) ++ [%{hd(tail) | "id" => "idle"}], idle, sites, {0, 0})
  end

  test "joint and trimmed proposals use the scalar costs and assigned credit" do
    balances = %{"a" => %{"x" => 0.3, "y" => 3}}
    sites = Map.new(0..3, &{"s#{&1}", %{"priority" => &1 + 1, "demand_s" => 3}})
    demand = Map.new(sites, fn {id, s} -> {id, s["demand_s"]} end)

    for n <- [12, 13, 129] do
      input = rows(n, 4)
      expensive = %{hd(input) | "id" => "unavailable", costs: %{"z" => 1}}
      {path, trimmed} = SharedDemand.capture_route([expensive | input], sites, 1, 1, 1, balances)

      if n == 12 do
        {_, reference} = Scalar.joint(input, demand, sites, {1, 1}, %{}, {0, []}, balances)
        assert path === reference
        assert trimmed == 0
      else
        reference = Scalar.route(input, demand, sites, {1, 1})
        providers = Map.new(sites, fn {id, _} -> {id, ["a"]} end)
        assert path === Scalar.retain(reference, sites, {balances, providers})
        assert trimmed == length(reference) - length(path)
      end
    end
  end

  test "failed work and out-of-scope acceptances halt before the next group" do
    for invalid <- [
          fn a -> [a, a] end,
          fn a -> [%{a | "id" => "stale"}] end,
          fn a -> [%{a | "asset_id" => "b"}] end,
          fn a -> [%{a | "request_id" => "other"}] end
        ] do
      assert {:error, {:invalid_shared_demand_acceptance, _}} =
               partition(fn store, opts, requests ->
                 SharedDemand.fold_routes(store, nil, opts, 0, requests, [], fn [row], _, [] ->
                   {:ok, [:seen], invalid.(row)}
                 end)
               end)
    end

    assert {:error, :refused} =
             partition(fn store, opts, requests ->
               SharedDemand.fold_routes(store, nil, opts, 0, requests, [], fn _, _, _ ->
                 {:error, :refused}
               end)
             end)

    for n <- [12, 13] do
      sites = %{"s0" => %{"priority" => 1, "demand_s" => 3}}

      assert_raise RuntimeError, "admission refused", fn ->
        SharedDemand.select_groups([rows(n, 1)], n, sites, 1, 1, 1, fn _ ->
          raise "admission refused"
        end)
      end
    end
  end

  test "wide partial scores enter floating arithmetic on the executing VM" do
    # The integral prefix is 2^65 - 2049. Adding one can lose the last
    # booking under single rounding. Adding 8192 keeps it under either profile.
    unit = Integer.pow(2, 32)

    for {scale, tail} <- [{Integer.pow(2, 27), 8192.0}, {unit, 1.0}, {unit, 8192.0}] do
      sites = %{
        "a" => %{"demand_s" => scale, "priority" => 2 * scale - 1},
        "b" => %{"demand_s" => scale, "priority" => 1},
        "c" => %{"demand_s" => 10000, "priority" => 1}
      }

      demand = Map.new(sites, fn {id, s} -> {id, s["demand_s"]} end)

      windows =
        for {id, start, credit} <- [{"a", 0, scale}, {"b", 1, scale - 2049}, {"c", 2, tail}] do
          %{
            "id" => id,
            "site" => id,
            "asset" => "sat",
            "start_s" => start,
            "end_s" => start + 1,
            credit: credit
          }
        end

      {expected, reverse} = Scalar.joint(windows, demand, sites, {0, 0}, %{}, {0, []}, nil)
      {score, path} = Native.joint(windows, demand, sites, {0, 0}, nil)
      assert path === reverse
      assert score === expected
      {route, _, 0, {:exact, _, value}} = Native.route(windows, demand, sites, {0, 0})
      assert route === Scalar.route(windows, demand, sites, {0, 0})
      assert route === Enum.reverse(reverse)
      assert value === expected

      if tail == 8192.0 do
        assert is_float(expected)
        assert <<score::float>> == <<expected::float>>
        assert <<value::float>> == <<expected::float>>
      end
    end
  end

  test "ordered numeric debit crosses the regular scheduler bound without rounding changes" do
    for count <- [0, 1, 32, 33, 64] do
      debits = for i <- 1..count//1, do: {rem(i, 3), 0.1}
      ledger = %{0 => 1, 1 => 2, 2 => 3}

      expected =
        Enum.reduce(debits, ledger, fn {id, s}, acc -> Map.update!(acc, id, &max(0, &1 - s)) end)

      assert Native.commit(ledger, debits) === expected
    end
  end

  test "the sweep can lose a locally weaker alternative with more future service" do
    sites = %{
      "red" => %{"demand_s" => 5, "priority" => 1},
      "blue" => %{"demand_s" => 4, "priority" => 1}
    }

    first =
      for i <- 1..4,
          do: %{"id" => "red#{i}", "asset" => "a", "site" => "red", "start_s" => 0, "end_s" => 5}

    [w | _] = first
    blue = %{w | "id" => "blue", "site" => "blue", "end_s" => 4}
    late = %{w | "id" => "late", "start_s" => 5, "end_s" => 10}
    short = [blue, late | first]
    assert SharedDemand.plan!(short, sites, 0)["weighted_score"] == 9
    padding = for i <- 1..123, do: %{w | "id" => "z#{i}"}
    long = short ++ padding
    ledger = %{"red" => 5, "blue" => 4}
    assert {[^blue, ^late], _, _, _} = Native.route(short, ledger, sites, {0, 0})
    {path, _, _, {:row_limit, _, score}} = Native.route(long, ledger, sites, {0, 0})
    assert path === Scalar.route(long, ledger, sites, {0, 0})
    assert score == 5
    assert Enum.map(path, & &1["id"]) == ["red1"]
  end

  test "equal integer and floating scores at one endpoint occupy separate sweep slots" do
    sites = Map.new(~w(red blue bridge), &{&1, %{"demand_s" => 2, "priority" => 1}})
    ledger = Map.new(sites, fn {id, _} -> {id, 2} end)

    window = fn id, site, a, b ->
      %{"id" => id, "site" => site, "asset" => "a", "start_s" => a, "end_s" => b}
    end

    # Two ways to reach a bridge with score two precede two red visits.
    # Merging their score keys would leave room for blue before the final red.
    rows =
      [
        window.("p", "red", 0, 1),
        window.("q", "red", 0, 1),
        window.("a", "bridge", 1, 2),
        window.("b", "red", 0, 2),
        window.("c", "red", 0, 2),
        window.("d", "blue", 0, 2),
        window.("last", "red", 2, 4)
      ] ++
        for(i <- 1..122, do: window.("z#{i}", "red", 0, 2))

    for {duration, expected} <- [{1, 4}, {1.0, 3}] do
      input = List.update_at(rows, 1, &Map.put(&1, :credit, duration))
      {path, _, _, {:row_limit, _, score}} = Native.route(input, ledger, sites, {0, 0})
      assert path === Scalar.route(input, ledger, sites, {0, 0})
      assert score == expected
    end
  end

  test "malformed plans retain public validation errors" do
    [w] = rows(1, 1)
    sites = %{"s0" => %{"priority" => 1, "demand_s" => 1}}

    assert_raise ArgumentError, "invalid worker count", fn ->
      SharedDemand.plan!([], sites, 0, 0)
    end

    for bad <- [[w, w], [%{w | "end_s" => 3}], [%{w | "site" => "unknown"}]] do
      assert_raise ArgumentError, "invalid or duplicate service window w1", fn ->
        SharedDemand.plan!(bad, sites, 0)
      end
    end
  end
end
