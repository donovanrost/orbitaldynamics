defmodule Orbital.MissionAnalysis.Attitude.Evaluator.ChecksTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.Attitude.Evaluator.Checks
  alias Orbital.MissionAnalysis.Resource.{Battery, DataStorage, Model, ThermalNetwork}
  alias Orbital.MissionAnalysis.Support.ReplayCache

  @cache %{
    evaluations: 3,
    values: %{},
    resource: %{evaluations: 5, planned_edges: :committed},
    proposal_bounds: %{"a" => %{ledger: :committed}},
    resource_prefix: :committed,
    path: :initial
  }

  test "prepared session orders apply only to screened proposals and never to insertions" do
    energy = Model.screen_order(Code.ensure_loaded!(Battery), struct(Battery.Session), %{})
    network = Model.screen_order(Code.ensure_loaded!(ThermalNetwork), %{}, %{})
    assert energy == :after_paths
    assert network == :first_booking
    assert Model.screen_order(Code.ensure_loaded!(DataStorage), %{}, %{}) == :after_paths

    prepare = fn orders ->
      models = Enum.map(orders, &%{screen_order: &1})

      %{
        route_screens: true,
        resource: %{policy: %{compact_replay: true}, prepared: %{"a" => models}}
      }
    end

    timeline = [%{"starts_at_s" => 1, "ends_at_s" => 2}, %{"starts_at_s" => 5, "ends_at_s" => 6}]
    assert Checks.order([], 1, "a", prepare.([energy])) == :after_paths
    cache = prepare.([energy, network])
    assert Checks.order([], 1, "a", cache) == {:before_paths, []}
    assert Checks.order(timeline, 7, "a", cache) == :after_paths

    cache = prepare.([network, :append])
    assert Checks.order(timeline, 6, "a", cache) == {:before_paths, timeline}
    assert Checks.order(timeline, 3, "a", cache) == :after_paths
    assert Checks.order([], 1, "b", cache) == :after_paths
    assert Checks.order([], 1, "a", Map.delete(cache, :route_screens)) == :after_paths

    assert Checks.order([], 1, "a", put_in(cache.resource.policy.compact_replay, false)) ==
             :after_paths

    assert ReplayCache.run(true, fn -> Checks.order(timeline, 7, "a", cache) end) == :after_paths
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
               Checks.early(check.(@cache), @cache, %{}, fn _ ->
                 flunk("unexpected path check")
               end)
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

      old =
        with {:ok, points, details, checked} <- paths.(@cache) do
          Checks.finish(assess(status).(checked), points, details)
        end

      actual = Checks.early(assess(status).(@cache), @cache, %{}, paths)
      assert match?({:ok, _, _, _}, old) == match?({:ok, _, _, _}, actual)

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
    assert Checks.early(error, @cache, %{}, fn _ -> flunk() end) == error

    assert {:error, :path_evaluation_budget_exhausted, %{resource: %{evaluations: 7}}} =
             Checks.early(assess("unknown").(@cache), @cache, %{}, fn c ->
               {:error, :path_evaluation_budget_exhausted, c}
             end)
  end
end
