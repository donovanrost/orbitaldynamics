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

      case kind do
        :solar -> refute stats["thermal_batch_rows"]
        :outside -> assert stats["electrothermal_rows"] == 2
        _ -> assert stats["electrothermal_rows"] == 10
      end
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

  test "the solar oracle preserves every shared edge and the first affected interval" do
    for {name, opts} <- ResourceReplayCase.cases() do
      {report, 33} = ResourceReplayCase.run(inputs(:solar, false, opts))

      [net, memory] =
        for m <- Orbital.MissionAnalysis.ReportData.encode(report)["models"], do: hd(m["levels"])

      expected = ResourceReplayCase.reference(name)
      assert length(expected) == 10
      assert length(net["samples"]) == 11

      for {sample, {values, latch}} <- Enum.zip(tl(net["samples"]), expected) do
        x = sample["state"]
        assert x["heaters"]["strip"] == latch

        actual = [
          sample["starts_at_s"],
          sample["metrics"]["battery"]["generation_w"],
          x["soc"],
          x["polarization_v"],
          x["heat_j"],
          x["temperature_k"]["wing"]
        ]

        for {{a, b}, i} <- Enum.with_index(Enum.zip(actual, values)) do
          abs_tol = if i == 1, do: 1.0e-9, else: 1.0e-12
          assert_in_delta a, b, abs_tol + 1.0e-12 * abs(b)
        end
      end

      assert memory["final_state"]["stored_bit"] == if(opts[:required] > 0, do: 0, else: 108)

      case opts[:issue] do
        "none" ->
          assert net["first_issue"] == :null and memory["first_issue"] == :null

        "reserve" ->
          assert net["first_issue"]["starts_at_s"] == 60

        "thermal" ->
          assert net["first_issue"]["starts_at_s"] == 50

          limit =
            get_in(net, ~w(final_state thermal_history wing limits thermal_wing_operating_hot))

          assert_in_delta limit["first_crossing_s"], 56.02791719418366, 1.0e-9

        "delivery" ->
          assert memory["first_issue"]["starts_at_s"] == 0
      end
    end
  end

  defp peer do
    {:ok, p, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(p), do: :peer.stop(p) end)
    :ok = :peer.call(p, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(p, Application, :ensure_all_started, [:orbital_mission_analysis])
    p
  end

  defp hold(p) do
    task =
      Task.async(fn ->
        try do
          :peer.call(p, ResourceReplayCase, :worker, [:linked, [hold: true]], 20_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             :peer.call(p, ResourceReplayCase, :ready?, [])
           end)

    task
  end

  @tag :integration
  test "opposite placement, reversed publication and worker loss preserve evidence and charges" do
    a = peer()
    b = peer()
    refute :peer.call(a, System, :pid, []) == :peer.call(b, System, :pid, [])

    jobs =
      [{:energy, []}, {:fixed, []}, {:linked, []}] ++
        for {_, opts} <- ResourceReplayCase.cases(), do: {:solar, opts}

    expected =
      for {kind, opts} <- jobs do
        result = ResourceReplayCase.worker(kind, opts)
        {_, _, 33, stats} = result
        assert stats["recorder_native_prepared"] == 10

        if kind == :solar,
          do: refute(stats["electrothermal_rows"]),
          else: assert(stats["electrothermal_rows"] == 10)

        result
      end

    for {left, right} <- [{a, b}, {b, a}] do
      pending = hold(left)

      for {{kind, opts}, result} <- Enum.reverse(Enum.zip(jobs, expected)) do
        assert :peer.call(right, ResourceReplayCase, :worker, [kind, opts]) === result
      end

      :publish = :peer.call(left, ResourceReplayCase, :publish, [])
      assert Task.await(pending) === Enum.at(expected, 2)
    end

    lost = hold(a)
    :ok = :peer.stop(a)
    assert Task.await(lost) == :lost
    assert :peer.call(b, ResourceReplayCase, :worker, [:linked, []]) === Enum.at(expected, 2)
  end
end
