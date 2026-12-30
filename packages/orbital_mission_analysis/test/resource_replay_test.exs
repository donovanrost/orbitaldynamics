defmodule Orbital.MissionAnalysis.ResourceReplayTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.{Budget, ResourceReplayCase}
  import ResourceReplayCase, only: [inputs: 2, inputs: 3]

  test "paired storage, network and recorder preserve ordered scalar terms and bytes" do
    for kind <- [:energy, :fixed, :linked, :reserve, :outside, :solar],
        compact <- [true, false] do
      args = inputs(kind, compact)
      replay = fn -> ResourceReplayCase.run(args) end
      expected = Budget.run(true, nil, replay)
      {actual, stats} = Budget.with_stage_times(replay)
      assert actual === expected

      assert :erlang.term_to_binary(actual, [:deterministic]) ==
               :erlang.term_to_binary(expected, [:deterministic])

      {%{"models" => [%{"levels" => [net]}, %{"levels" => [memory]}]}, _} = actual
      assert memory["final_state"].value["stored_bit"] == 108

      if kind == :outside do
        assert net["status"] == "unknown"
      else
        state = net["final_state"].value
        assert state["heater_energy_j"] == 20.0
        if kind == :linked, do: assert(state["heat_j"] < 0)
        if kind == :reserve, do: assert(net["first_issue"] != :null)
      end

      if kind == :solar, do: refute(stats["thermal_batch_rows"])
    end
  end

  test "work and admission limits stop inside a paired evaluation" do
    args = inputs(:linked, false)

    assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
      Budget.with_admission(%{replay_evaluations: 5}, fn -> ResourceReplayCase.run(args) end)
    end

    Budget.run(true, %{"max_evaluations" => 5}, fn ->
      assert catch_throw(ResourceReplayCase.run(args)) == :planning_work_budget_exhausted
      assert Budget.counts()["resource"] == 5
    end)
  end

  test "early halt, short suffix and partial budget preserve the first unconsumed row" do
    for opts <- [[fail: 10], [budget: 5], [stop: 1290.0]] do
      args = inputs(:linked, false, opts)
      replay = fn -> ResourceReplayCase.run(args) end
      assert replay.() === Budget.run(true, nil, replay)
    end
  end
end
