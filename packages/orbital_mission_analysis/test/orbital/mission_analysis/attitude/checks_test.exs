defmodule Orbital.MissionAnalysis.Attitude.Evaluator.ChecksTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Attitude.Evaluator.Checks
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, Thermal, ThermalNetwork}
  alias Orbital.MissionAnalysis.Support.ReplayCache

  @cache %{
    evaluations: 3,
    values: %{},
    resource: %{evaluations: 5, planned_edges: :committed},
    proposal_bounds: %{"a" => %{ledger: :committed}},
    resource_prefix: :committed,
    path: :initial
  }

  test "only an empty screened fleet timeline with an early model changes order" do
    prepare = fn modules ->
      models = Enum.map(modules, &%{module: Code.ensure_loaded!(&1)})

      %{
        route_screens: true,
        resource: %{policy: %{compact_replay: true}, prepared: %{"a" => models}}
      }
    end

    for modules <- [[Battery], [Battery, Thermal], [DataStorage]] do
      assert Checks.order([], "a", prepare.(modules)) == :after_paths
    end

    cache = prepare.([Battery, ThermalNetwork])
    assert Checks.order([], "a", cache) == :before_paths
    assert Checks.order([%{}], "a", cache) == :after_paths
    assert Checks.order([], "b", cache) == :after_paths
    assert Checks.order([], "a", Map.delete(cache, :route_screens)) == :after_paths

    assert Checks.order([], "a", put_in(cache.resource.policy.compact_replay, false)) ==
             :after_paths

    assert ReplayCache.run(true, fn -> Checks.order([], "a", cache) end) == :after_paths
  end

  defp assess(status) do
    fn cache ->
      trial = %{
        cache
        | evaluations: cache.evaluations + 1,
          resource: %{evaluations: cache.resource.evaluations + 2, planned_edges: :trial},
          proposal_bounds: %{"a" => %{ledger: :trial}},
          resource_prefix: :trial,
          values: %{resource: true}
      }

      {:ok, %{"status" => status}, trial}
    end
  end

  defp pass(cache), do: {:ok, [:profile], %{"path_checks" => %{}}, %{cache | path: :checked}}

  test "only a decisive violation skips paths, including a screened violation" do
    for check <- [assess("violated"), fn c -> {:screened, :witness, c} end] do
      assert {:infeasible, :resource_feasibility_violated, _, _} =
               Checks.run(
                 :before_paths,
                 @cache,
                 %{},
                 fn _ -> flunk("unexpected path check") end,
                 check
               )
    end
  end

  test "every verdict pair preserves acceptance and gives a path failure priority over unknown" do
    for status <- ~w(supported not_enabled unknown violated),
        path <- [:ok, :infeasible, :unknown] do
      paths = fn cache ->
        if path == :ok,
          do: pass(cache),
          else: {path, :path_issue, %{"path_checks" => :failure}, %{cache | path: :failed}}
      end

      old = Checks.run(:after_paths, @cache, %{}, paths, assess(status))
      actual = Checks.run(:before_paths, @cache, %{}, paths, assess(status))
      assert elem(old, 0) == :ok == (elem(actual, 0) == :ok)

      cond do
        status == "violated" ->
          assert {:infeasible, :resource_feasibility_violated, _, _} = actual

        path != :ok ->
          assert {^path, :path_issue, details, next} = actual
          assert details === elem(old, 2)
          expected = put_in(@cache.resource.evaluations, 7)
          assert next === %{expected | evaluations: 4, path: :failed}

        true ->
          assert elem(actual, 0) == if(status == "unknown", do: :unknown, else: :ok)
          assert elem(actual, 2) === elem(old, 2)
          assert elem(actual, 3).path == :checked
          assert elem(actual, 3).resource_prefix == :trial
      end
    end
  end

  test "hard errors and exhausted budgets propagate without further checks" do
    error = {:error, :resource_evaluation_budget_exhausted, @cache}
    assert Checks.run(:before_paths, @cache, %{}, fn _ -> flunk() end, fn _ -> error end) == error

    assert {:error, :path_evaluation_budget_exhausted, %{resource: %{evaluations: 7}}} =
             Checks.run(
               :before_paths,
               @cache,
               %{},
               fn c -> {:error, :path_evaluation_budget_exhausted, c} end,
               assess("unknown")
             )
  end
end
