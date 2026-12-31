defmodule Orbital.Astro.ScenarioRunnerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Orbital.Astro.ScenarioRunner

  test "evaluates scenarios concurrently while preserving input order" do
    parent = self()
    scenarios = for id <- [:a, :b, :c, :d], do: %{id: id}

    propagator = fn scenario ->
      send(parent, {:started, scenario.id, self()})

      receive do
        :continue -> {:ok, %{scenario_id: scenario.id}}
      after
        1_000 -> {:error, :not_released}
      end
    end

    runner =
      Task.async(fn ->
        ScenarioRunner.run(scenarios,
          propagator: propagator,
          max_concurrency: 4,
          timeout: 2_000
        )
      end)

    started =
      for _ <- scenarios do
        receive do
          {:started, id, pid} -> {id, pid}
        after
          1_000 -> flunk("expected all scenarios to start before releasing workers")
        end
      end

    assert started |> Enum.map(&elem(&1, 0)) |> Enum.sort() == [:a, :b, :c, :d]

    Enum.each(started, fn {_id, pid} -> send(pid, :continue) end)

    results = Task.await(runner, 2_000)

    assert Enum.map(results, & &1.scenario_id) == [:a, :b, :c, :d]
    assert Enum.map(results, & &1.scenario_index) == [0, 1, 2, 3]
    assert Enum.all?(results, &(&1.status == :ok))
    assert Enum.all?(results, &(&1.node == node()))
  end

  test "converts propagator errors into result structs" do
    scenarios = [%{id: :bad}]
    propagator = fn _scenario -> {:error, :failed_propagation} end

    assert [
             %ScenarioRunner.Result{
               scenario_id: :bad,
               status: :error,
               error: :failed_propagation
             }
           ] = ScenarioRunner.run(scenarios, propagator: propagator)
  end

  test "preserves selected source-manifest indexes" do
    scenarios = [%{id: :a}, %{id: :c}]
    propagator = fn scenario -> {:ok, %{scenario_id: scenario.id}} end

    results =
      ScenarioRunner.run(scenarios,
        propagator: propagator,
        scenario_indexes: [0, 2]
      )

    assert Enum.map(results, & &1.scenario_id) == [:a, :c]
    assert Enum.map(results, & &1.scenario_index) == [0, 2]

    assert_raise ArgumentError, ~r/unique ascending/, fn ->
      ScenarioRunner.run(scenarios,
        propagator: propagator,
        scenario_indexes: [2, 0]
      )
    end
  end

  test "preserves scenario id when a default task exits" do
    scenarios = [%{id: :exiting}]
    propagator = fn _scenario -> exit(:propagator_exit) end

    log =
      capture_log(fn ->
        assert [
                 %ScenarioRunner.Result{
                   scenario_id: :exiting,
                   scenario_index: 0,
                   status: :error,
                   error: {:task_exit, :propagator_exit}
                 }
               ] = ScenarioRunner.run(scenarios, propagator: propagator)
      end)

    assert log =~ ":propagator_exit"
  end

  test "preserves scenario id when a default task times out" do
    scenarios = [%{id: :timeout}]

    propagator = fn _scenario ->
      Process.sleep(:infinity)
    end

    assert [
             %ScenarioRunner.Result{
               scenario_id: :timeout,
               scenario_index: 0,
               status: :error,
               error: {:task_exit, :timeout}
             }
           ] = ScenarioRunner.run(scenarios, propagator: propagator, timeout: 1)
  end

  test "spreads work across multiple task supervisors while preserving input order" do
    scenarios = for id <- [:a, :b, :c, :d], do: %{id: id}
    propagator = fn scenario -> {:ok, %{scenario_id: scenario.id}} end

    results =
      ScenarioRunner.run(scenarios,
        propagator: propagator,
        max_concurrency: 2,
        task_supervisors: [
          Orbital.Astro.ScenarioSupervisor,
          Orbital.Astro.ScenarioSupervisor
        ]
      )

    assert Enum.map(results, & &1.scenario_id) == [:a, :b, :c, :d]
    assert Enum.map(results, & &1.scenario_index) == [0, 1, 2, 3]
    assert Enum.all?(results, &(&1.status == :ok))
    assert Enum.all?(results, &(&1.node == node()))
  end

  test "uses max concurrency per task supervisor in multi-supervisor mode" do
    parent = self()
    scenarios = for id <- [:a, :b, :c, :d], do: %{id: id}

    propagator = fn scenario ->
      send(parent, {:started, scenario.id, self()})

      receive do
        :continue -> {:ok, %{scenario_id: scenario.id}}
      after
        1_000 -> {:error, :not_released}
      end
    end

    runner =
      Task.async(fn ->
        ScenarioRunner.run(scenarios,
          propagator: propagator,
          max_concurrency: 2,
          task_supervisors: [
            Orbital.Astro.ScenarioSupervisor,
            Orbital.Astro.ScenarioSupervisor
          ]
        )
      end)

    started =
      for _ <- scenarios do
        receive do
          {:started, id, pid} -> {id, pid}
        after
          1_000 -> flunk("expected all scenarios to start before releasing workers")
        end
      end

    assert started |> Enum.map(&elem(&1, 0)) |> Enum.sort() == [:a, :b, :c, :d]

    Enum.each(started, fn {_id, pid} -> send(pid, :continue) end)

    results = Task.await(runner, 2_000)
    assert Enum.map(results, & &1.scenario_id) == [:a, :b, :c, :d]
  end

  test "chunks distributed task supervisor work while preserving input order" do
    parent = self()
    scenarios = for id <- [:a, :b, :c, :d], do: %{id: id}

    propagator = fn scenario ->
      send(parent, {:evaluated, scenario.id, self()})
      {:ok, %{scenario_id: scenario.id}}
    end

    results =
      ScenarioRunner.run(scenarios,
        propagator: propagator,
        max_concurrency: 2,
        task_chunk_size: 2,
        task_supervisors: [
          Orbital.Astro.ScenarioSupervisor,
          Orbital.Astro.ScenarioSupervisor
        ]
      )

    evaluations =
      for _ <- scenarios do
        receive do
          {:evaluated, id, pid} -> {id, pid}
        after
          1_000 -> flunk("expected every scenario to be evaluated")
        end
      end

    pids_by_id = Map.new(evaluations)

    assert pids_by_id[:a] == pids_by_id[:b]
    assert pids_by_id[:c] == pids_by_id[:d]
    assert pids_by_id[:a] != pids_by_id[:c]
    assert Enum.map(results, & &1.scenario_id) == [:a, :b, :c, :d]
  end

  test "resolves auto chunk size for distributed task supervisor waves" do
    assert ScenarioRunner.resolve_task_chunk_size(5,
             max_concurrency: 1,
             task_chunk_size: :auto,
             task_supervisors: [
               Orbital.Astro.ScenarioSupervisor,
               Orbital.Astro.ScenarioSupervisor
             ]
           ) == 2

    assert ScenarioRunner.task_chunking_recommendation(5,
             max_concurrency: 1,
             task_chunk_size: :auto,
             task_supervisors: [
               Orbital.Astro.ScenarioSupervisor,
               Orbital.Astro.ScenarioSupervisor
             ]
           ) == %{
             applied_task_chunk_size: 2,
             concurrent_task_batches: 2,
             policy: :auto,
             reason: "target_two_distributed_task_waves",
             recommended_task_chunk_size: 2,
             requested_task_chunk_size: :auto,
             supervisor_count: 2,
             target_wave_count: 2
           }
  end

  test "auto chunk size falls back to single-scenario chunks without supervisors" do
    assert ScenarioRunner.resolve_task_chunk_size(50,
             max_concurrency: 4,
             task_chunk_size: :auto
           ) == 1

    assert ScenarioRunner.task_chunking_recommendation(50,
             max_concurrency: 4,
             task_chunk_size: :auto
           ) == %{
             applied_task_chunk_size: 1,
             concurrent_task_batches: 4,
             policy: :not_applicable,
             reason: "task_chunking_requires_task_supervisors",
             recommended_task_chunk_size: 1,
             requested_task_chunk_size: :auto,
             supervisor_count: 0,
             target_wave_count: nil
           }
  end

  defmodule WaveGate do
    def whereis_name(lookup), do: lookup.()
  end

  @tag capture_log: true
  test "wave cleanup preserves unrelated messages, delivered results and timeout rows" do
    first = start_supervised!({Task.Supervisor, []}, id: :first)
    last = start_supervised!({Task.Supervisor, []}, id: :last)
    caller = self()
    marker = make_ref()
    send(caller, {marker, :keep})
    before = Process.info(caller, :monitors)

    # The caller launches chunks sequentially and arms the wave timer afterwards.
    # Hold the final lookup until both DOWNs are queued here. The successful
    # task sends its reply before its DOWN, so leave both for the collector.
    lookup = fn ->
      assert_receive {:started, 1, blocked}, 5_000
      assert_receive {:started, 2, ready}, 5_000
      assert_receive {:started, 3, exiting}, 5_000
      send(caller, {:blocked, blocked, Process.monitor(blocked)})
      await_downs([ready, exiting], System.monotonic_time(:millisecond) + 5_000)
      last
    end

    scenarios = for i <- 1..4, do: %{id: i}

    results =
      ScenarioRunner.run(scenarios,
        task_supervisors: [first, first, first, {:via, WaveGate, lookup}],
        max_concurrency: 1,
        timeout: 100,
        propagator: fn %{id: id} ->
          if id != 4, do: send(caller, {:started, id, self()})

          case id do
            1 -> Process.sleep(:infinity)
            2 -> :ready
            3 -> exit({:sensitive, self(), make_ref()})
            4 -> Process.sleep(:infinity)
          end
        end
      )

    timeout = {:task_timeout, 100}
    exited = {:task_exit, {:exited, node(), :other}}

    expected = fn id, status, value, error ->
      %ScenarioRunner.Result{
        scenario_id: id,
        scenario_index: id - 1,
        status: status,
        value: value,
        error: error,
        node: node()
      }
    end

    assert results == [
             expected.(1, :error, nil, timeout),
             expected.(2, :ok, :ready, nil),
             expected.(3, :error, nil, exited),
             expected.(4, :error, nil, timeout)
           ]

    assert_received {:blocked, pid, ref}
    assert_receive {:DOWN, ^ref, :process, ^pid, :killed}, 5_000
    assert Process.info(caller, :monitors) == before
    assert Process.info(caller, :messages) == {:messages, [{marker, :keep}]}
  end

  defp await_downs(pids, deadline) do
    {:messages, messages} = Process.info(self(), :messages)
    down = for {:DOWN, _, :process, pid, _} <- messages, do: pid

    missing = pids -- down

    if missing != [] do
      assert System.monotonic_time(:millisecond) < deadline,
             "missing task DOWNs for #{inspect(missing)}"

      :erlang.yield()
      await_downs(pids, deadline)
    end
  end

  test "a missing local supervisor still raises and cleans up earlier launches" do
    before = Process.info(self(), :monitors)

    assert {:noproc, _} =
             catch_exit(
               ScenarioRunner.run([%{id: 1}, %{id: 2}],
                 task_supervisors: [Orbital.Astro.ScenarioSupervisor, MissingSupervisor],
                 propagator: fn _ -> Process.sleep(:infinity) end
               )
             )

    assert Process.info(self(), :monitors) == before
  end
end
