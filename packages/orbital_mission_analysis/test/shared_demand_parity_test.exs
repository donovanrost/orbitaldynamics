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
end
