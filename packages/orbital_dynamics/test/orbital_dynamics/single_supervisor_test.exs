defmodule OrbitalDynamics.SingleSupervisorTest do
  use ExUnit.Case, async: false

  import OrbitalDynamics.DistributedPeer

  alias Orbital.Astro.{Scenario, ScenarioRunner, ScenarioSupervisor}
  alias Orbital.Foundation.{Epoch, Frame, Spacecraft, StateVector}
  alias Orbital.Studies.{ResultArtifact, Runner, Study}
  alias OrbitalDynamics.BarrierPropagator

  @moduletag :integration
  @indexes [3, 7, 10, 14]

  test "a later reply frees a slot before the first finishes, then loss preserves that reply" do
    with_worker(fn peer, remote ->
      run = direct(remote)
      computed(:a, remote)
      send(computed(:b, remote), :release)
      computed(:c, remote)
      refute_received {:computed, :d, _}

      # A second run has no replies at all when the peer disappears.
      no_reply = direct(remote)
      computed(:a, remote)
      computed(:b, remote)

      # Keep a second launch blocked in the supervisor while the first run is active.
      supervisor = :peer.call(peer, Process, :whereis, [ScenarioSupervisor])
      :ok = :sys.suspend(supervisor)
      launching = direct(remote)
      await_launch(supervisor, System.monotonic_time(:millisecond) + 5000)
      stop_peer(peer)

      assert [a, b, c, d] = Task.await(run)
      assert b.status == :ok and b.node == remote
      assert_lost([a, c, d], remote)
      assert_lost(Task.await(no_reply), remote)
      assert_lost(Task.await(launching), remote)
      assert_lost(Task.await(direct(remote)), remote)
    end)
  end

  test "a replacement with the same node name receives no queued scenarios" do
    name = :peer.random_name()

    with_worker(name, fn peer, remote ->
      run = direct(remote)
      computed(:a, remote)
      computed(:b, remote)

      # Queue the monitor signals, then make dispatch possible again before
      # the coordinator can process the loss and refill either slot.
      :erlang.suspend_process(run.pid)
      stop_peer(peer)

      with_worker(name, fn replacement, ^remote ->
        :erlang.resume_process(run.pid)
        assert_lost(Task.await(run), remote)
        assert :peer.call(replacement, Task.Supervisor, :children, [ScenarioSupervisor]) == []
        refute_received {:computed, _, _}
      end)
    end)
  end

  test "kill affects one slot and timeout retains the stream error" do
    with_worker(fn _peer, remote ->
      run = direct(remote, timeout: 1000)
      a = computed(:a, remote)
      Process.exit(computed(:b, remote), :kill)
      send(computed(:c, remote), :release)
      send(computed(:d, remote), :release)
      ref = Process.monitor(a)
      assert [a_row, b_row, c, d] = Task.await(run)
      assert a_row.error == {:task_exit, :timeout}
      assert_receive {:DOWN, ^ref, :process, ^a, :killed}
      assert b_row.error == {:task_exit, {:killed, remote}}
      assert c.status == :ok and d.status == :ok
    end)
  end

  test "a reply delivered before DOWN wins even with the timeout already queued" do
    with_worker(fn peer, remote ->
      run = direct(remote, timeout: 1000)
      a = computed(:a, remote)
      b = computed(:b, remote)

      # Hold the refill call open while A's timer and then its reply arrive.
      supervisor = :peer.call(peer, Process, :whereis, [ScenarioSupervisor])
      :ok = :sys.suspend(supervisor)

      try do
        send(b, :release)
        deadline = System.monotonic_time(:millisecond) + 5000
        await_launch(supervisor, deadline)
        await_timer(run.pid, deadline)
        ref = Process.monitor(a)
        send(a, :release)
        assert_receive {:DOWN, ^ref, :process, ^a, :normal}, 5000
      after
        :ok = :sys.resume(supervisor)
      end

      send(computed(:c, remote), :release)
      send(computed(:d, remote), :release)
      assert Enum.all?(Task.await(run), &(&1.status == :ok))
    end)
  end

  test "a missing supervisor on a live peer raises and cancels outstanding tasks" do
    with_worker(fn peer, remote ->
      run =
        Task.async(fn ->
          clean_run(fn ->
            reason = catch_exit(run_direct(remote, timeout: 1000))
            # A forgotten task timer would arrive after the exceptional return.
            Process.sleep(1200)
            reason
          end)
        end)

      a = computed(:a, remote)
      b = computed(:b, remote)
      ref = Process.monitor(b)
      true = :peer.call(peer, Process, :unregister, [ScenarioSupervisor])
      send(a, :release)
      assert {:noproc, {GenServer, :call, _}} = Task.await(run)
      assert_receive {:DOWN, ^ref, :process, ^b, :killed}, 5000
    end)
  end

  for trajectories <- [true, false] do
    @tag :tmp_dir
    test "study admission, loss and explicit subset retry with trajectories #{trajectories}",
         %{tmp_dir: dir} do
      outputs = if unquote(trajectories), do: [:trajectories], else: [:eclipses]
      study = Study.new!(:loss, scenarios(), outputs: outputs, propagator: BarrierPropagator)

      with_worker(fn peer, remote ->
        with_worker(fn survivor, other ->
          opts = options(remote)
          run = Task.async(fn -> OrbitalDynamics.run_study(study, opts) end)
          computed(:a, remote)
          send(computed(:b, remote), :release)
          computed(:c, remote)
          stop_peer(peer)
          assert {:ok, result} = Task.await(run)

          assert [%{scenario_id: :b, scenario_index: 1, node: ^remote}] =
                   result.trajectory_results ++ result.omitted_trajectories

          assert Enum.empty?(result.omitted_trajectories) == unquote(trajectories)
          assert {:error, {:node_unavailable, ^remote}} = Runner.run(study, opts)
          report = reopen(result, dir, "source", remote, [0, 2, 3])

          assert {:ok, %{scenario_indexes: [0, 2, 3]}} =
                   Runner.failed_scenario_retry_plan(study, report)

          assert {:error, {:node_unavailable, ^remote}} = Runner.retry_failed(study, report, opts)

          retry = fn -> Runner.retry_failed(study, report, options(other)) end
          success = Task.async(retry)
          for id <- [:a, :c, :d], do: send(computed(id, other), :release)
          assert {:ok, retried} = Task.await(success)
          assert retried.errors == []
          successes = retried.trajectory_results ++ retried.omitted_trajectories

          assert Enum.map(successes, &{&1.scenario_index, &1.node}) == [
                   {0, other},
                   {2, other},
                   {3, other}
                 ]

          assert Enum.empty?(retried.omitted_trajectories) == unquote(trajectories)
          refute_received {:computed, _, _}

          # Reuse the same source report. This time the explicit retry itself loses its peer.
          lost = Task.async(retry)
          send(computed(:a, other), :release)
          computed(:c, other)
          computed(:d, other)
          stop_peer(survivor)
          assert {:ok, partial} = Task.await(lost)
          reopen(partial, dir, "retry", other, [2, 3])
          refute_received {:computed, _, _}
        end)
      end)
    end
  end

  defp reopen(result, dir, name, remote, indexes) do
    assert Enum.map(result.errors, & &1.scenario_index) == indexes
    assert_lost(result.errors, remote)

    path =
      ResultArtifact.write_json!(ResultArtifact.build(result), Path.join(dir, name <> ".json"))

    assert {:ok, %{"execution_report" => report}} = ResultArtifact.resume_check(path)
    assert report["completed_scenario_count"] == 1
    assert report["failed_scenario_count"] == length(indexes)
    assert Enum.map(report["failed_scenarios"], & &1["scenario_index"]) == indexes

    for row <- report["failed_scenarios"] do
      assert row["error"] == ["task_exit", ["nodedown", Atom.to_string(remote)]]
    end

    report
  end

  defp assert_lost(rows, remote) do
    for row <- rows do
      assert row.error == {:task_exit, {:nodedown, remote}}
      assert row.node == node()
    end
  end

  defp direct(remote, opts \\ []) do
    Task.async(fn -> clean_run(fn -> run_direct(remote, opts) end) end)
  end

  defp run_direct(remote, opts) do
    rows =
      ScenarioRunner.run(
        scenarios(),
        opts ++
          options(remote) ++
          [propagator: BarrierPropagator, scenario_indexes: @indexes, task_chunk_size: 4]
      )

    assert Enum.map(rows, & &1.scenario_index) == @indexes
    assert Enum.map(rows, & &1.scenario_id) == [:a, :b, :c, :d]
    rows
  end

  defp clean_run(fun) do
    unrelated = make_ref()
    send(self(), {unrelated, :keep})
    monitors = Process.info(self(), :monitors)
    result = fun.()
    assert Process.info(self(), :monitors) == monitors
    assert Process.info(self(), :messages) == {:messages, [{unrelated, :keep}]}
    result
  end

  defp await_timer(pid, deadline) do
    {:messages, messages} = Process.info(pid, :messages)

    unless Enum.any?(messages, &match?({:scenario_timeout, _}, &1)) do
      assert System.monotonic_time(:millisecond) < deadline,
             inspect(Process.info(pid, [:messages, :current_function, :status, :monitors]))

      Process.sleep(5)
      await_timer(pid, deadline)
    end
  end

  defp options(remote), do: [task_supervisor: {ScenarioSupervisor, remote}, max_concurrency: 2]

  defp computed(id, remote) do
    assert_receive {:computed, ^id, pid}, 5000
    assert node(pid) == remote
    pid
  end

  defp with_worker(name \\ :peer.random_name(), fun) do
    {:ok, peer, remote, cleanup} = start_peer(name)

    try do
      :ok = :peer.call(peer, :persistent_term, :put, [BarrierPropagator, self()])
      fun.(peer, remote)
    after
      stop_peer(peer)
      cleanup.()
    end
  end

  defp scenarios do
    state =
      StateVector.new!(
        {7000.0, 0.0, 0.0},
        {0.0, 7.55, 0.0},
        Epoch.new!(0.0, :tdb),
        Frame.earth_inertial_j2000()
      )

    for id <- [:a, :b, :c, :d] do
      Scenario.new!(id, Spacecraft.new!(:sat, 250.0), state,
        duration_s: 120.0,
        output_step_s: 60.0
      )
    end
  end
end
