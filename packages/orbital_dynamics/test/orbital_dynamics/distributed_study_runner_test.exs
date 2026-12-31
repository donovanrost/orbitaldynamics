defmodule OrbitalDynamics.DistributedStudyRunnerTest do
  use ExUnit.Case, async: false

  @moduletag :integration

  alias Orbital.{
    Foundation.CentralBody,
    Foundation.Epoch,
    Foundation.Frame,
    Astro.Scenario,
    Foundation.Spacecraft,
    Foundation.StateVector,
    Studies.Study
  }

  test "can run a study through a remote task supervisor when distribution is available" do
    case start_peer() do
      {:ok, peer, peer_node, cleanup} ->
        try do
          earth = CentralBody.earth()
          study = Study.new!(:remote_study, [scenario(:a, earth)], outputs: [:trajectories])

          assert {:ok, result_set} =
                   OrbitalDynamics.run_study(study,
                     task_supervisor: {Orbital.Astro.ScenarioSupervisor, peer_node},
                     max_concurrency: 1
                   )

          assert [%{scenario_id: :a, node: ^peer_node}] = result_set.trajectory_results
          alias Orbital.Foundation.LeapSeconds
          alias Orbital.Studies.DatasetLock

          alias Orbital.Studies.Checkpoint.Implementation
          {:ok, local} = Implementation.fingerprint(study.propagator)
          changed = put_in(local, ["code", "orbital_astro"], "different")

          assert {:error,
                  {:node_implementation_mismatch, ^peer_node,
                   {"implementation.code.orbital_astro", "different", _}}} =
                   Implementation.verify_node(peer_node, study.propagator, changed)

          bytes =
            String.replace(
              File.read!("../orbital_foundation/test/support/Leap_Second.dat"),
              "28 June 2027",
              "1 January 2028"
            ) <>
              "61587.0 1 7 2027 38\n"

          {:ok, h} =
            LeapSeconds.pin(bytes, :leap_second_dat, Orbital.Artifact.Encoding.sha256_hex(bytes))

          assert :ok = DatasetLock.verify_node(peer_node, h)

          assert {:error, {:node_dataset_check_failed, ^peer_node, :leap_table_mismatch}} =
                   DatasetLock.verify_node(peer_node, %{h | bytes: bytes <> " "})

          assert {:ok, pinned} =
                   OrbitalDynamics.run_study(study,
                     leap_seconds: h,
                     task_supervisor: {Orbital.Astro.ScenarioSupervisor, peer_node},
                     max_concurrency: 1
                   )

          assert [%{node: ^peer_node}] = pinned.trajectory_results

          assert {:ok, lock} =
                   DatasetLock.from_result(Orbital.Studies.ResultArtifact.build(pinned))

          assert List.last(lock)["ref"] == Orbital.Artifact.Dataset.ref(h.dataset)

          assert {:ok, replay} =
                   OrbitalDynamics.run_study(study, leap_seconds: h, expected_datasets: lock)

          assert hd(replay.trajectory_results).trajectory ==
                   hd(pinned.trajectory_results).trajectory

          assert result_set.metadata.run["metadata"]["execution_mode"] == "remote_task_supervisor"

          assert result_set.metadata.run["metadata"]["task_supervisor_node"] ==
                   Atom.to_string(peer_node)
        after
          stop_peer(peer)
          cleanup.()
        end

      {:skip, _reason} ->
        :ok
    end
  end

  test "can distribute a study across local and remote task supervisors" do
    case start_peer() do
      {:ok, peer, peer_node, cleanup} ->
        try do
          earth = CentralBody.earth()

          scenarios =
            for id <- [:a, :b, :c, :d] do
              scenario(id, earth)
            end

          study = Study.new!(:distributed_study, scenarios, outputs: [:trajectories])

          assert {:ok, result_set} =
                   OrbitalDynamics.run_study(study,
                     task_supervisors: [
                       Orbital.Astro.ScenarioSupervisor,
                       {Orbital.Astro.ScenarioSupervisor, peer_node}
                     ],
                     max_concurrency: 4
                   )

          assert Enum.map(result_set.trajectory_results, & &1.scenario_id) == [:a, :b, :c, :d]

          assert result_set.metadata.run["metadata"]["execution_mode"] ==
                   "distributed_task_supervisors"

          assert result_set.metadata.run["metadata"]["task_supervisor_nodes"] == [
                   Atom.to_string(node()),
                   Atom.to_string(peer_node)
                 ]

          node_counts =
            result_set.trajectory_results
            |> Enum.group_by(& &1.node)
            |> Map.new(fn {node, rows} -> {node, length(rows)} end)

          assert node_counts[node()] == 2
          assert node_counts[peer_node] == 2
        after
          stop_peer(peer)
          cleanup.()
        end

      {:skip, _reason} ->
        :ok
    end
  end

  test "sampled mission discovery preserves complete reports across nodes" do
    alias Orbital.MissionReference.ReferenceMission

    case start_peer() do
      {:ok, peer, peer_node, cleanup} ->
        try do
          base =
            ReferenceMission.load!(
              "../orbital_mission_reference/priv/studies/small_constellation.json"
            )

          assets = for i <- 1..33, do: %{hd(base["assets"]) | "id" => "peer-#{i}"}
          mission = %{base | "assets" => assets}
          expected = ReferenceMission.run!(mission, include_samples: false)

          assert ReferenceMission.run!(mission,
                   include_samples: false,
                   discovery_workers: 2,
                   discovery_nodes: [peer_node, node()]
                 ) == expected
        after
          stop_peer(peer)
          cleanup.()
        end

      {:skip, _reason} ->
        :ok
    end
  end

  @tag :tmp_dir
  test "a lost task or peer affects only its own chunk and retry runs on the survivor", %{
    tmp_dir: dir
  } do
    alias Orbital.Astro.{ScenarioRunner, ScenarioSupervisor}
    alias Orbital.Studies.{ResultArtifact, Runner}
    alias OrbitalDynamics.BarrierPropagator

    {:ok, peer, remote, cleanup} = start_peer()

    try do
      :ok = :peer.call(peer, :persistent_term, :put, [BarrierPropagator, self()])

      scenarios =
        for id <- [:a, :b, :c, :d, :e, :f, :g, :h], do: scenario(id, CentralBody.earth())

      opts = [
        task_supervisors: [ScenarioSupervisor, {ScenarioSupervisor, remote}],
        max_concurrency: 1,
        task_chunk_size: 2
      ]

      indexes = Enum.take_every(10..24, 2)

      run = fn ->
        ScenarioRunner.run(
          scenarios,
          opts ++ [scenario_indexes: indexes, propagator: BarrierPropagator]
        )
      end

      task = Task.async(run)
      assert_receive {:computed, :c, pid}, 5000
      assert node(pid) == remote
      Process.exit(pid, :kill)
      assert_receive {:computed, :g, pid}, 5000
      send(pid, :release)
      assert_receive {:computed, :h, ^pid}, 5000
      send(pid, :release)
      rows = Task.await(task)
      assert Enum.map(rows, & &1.scenario_index) == indexes

      assert Enum.filter(rows, &(&1.status == :error)) |> Enum.map(&{&1.scenario_id, &1.error}) ==
               [c: {:task_exit, {:killed, remote}}, d: {:task_exit, {:killed, remote}}]

      # Hold the coordinator until a successful reply is in its mailbox.
      delivered =
        Task.async(fn ->
          ScenarioRunner.run(Enum.take(scenarios, 2),
            task_supervisors: [{ScenarioSupervisor, remote}],
            max_concurrency: 2,
            propagator: BarrierPropagator
          )
        end)

      assert_receive {:computed, :a, completed}, 5000
      assert_receive {:computed, :b, _}, 5000
      :erlang.suspend_process(delivered.pid)
      monitor = Process.monitor(completed)
      send(completed, :release)
      assert_receive {:DOWN, ^monitor, :process, ^completed, :normal}, 5000

      assert {:messages, [{_, [{0, %{status: :ok}}]} | _]} =
               Process.info(delivered.pid, :messages)

      # The second wave will dispatch to the same supervisor after it has disappeared.
      task = Task.async(run)

      study =
        Study.new!(:lost_worker, Enum.take(scenarios, 2),
          outputs: [:trajectories],
          propagator: BarrierPropagator
        )

      study_task = Task.async(fn -> Runner.run(study, Keyword.put(opts, :task_chunk_size, 1)) end)
      assert_receive {:computed, :c, _}, 5000
      assert_receive {:computed, :b, _}, 5000
      # Disconnect while a launch call is queued, before it has a task reference.
      supervisor = :peer.call(peer, Process, :whereis, [ScenarioSupervisor])
      :ok = :sys.suspend(supervisor)
      launching = Task.async(run)
      await_launch(supervisor, System.monotonic_time(:millisecond) + 5000)
      stop_peer(peer)
      :erlang.resume_process(delivered.pid)

      assert [%{status: :ok}, %{error: {:task_exit, {:nodedown, ^remote}}}] =
               Task.await(delivered)

      for worker <- [task, launching] do
        rows = Task.await(worker)

        assert Enum.map(rows, & &1.scenario_index) == indexes

        for row <- rows do
          if row.scenario_id in [:c, :d, :g, :h] do
            assert row.error == {:task_exit, {:nodedown, remote}}
            assert row.node == node()
          else
            assert row.status == :ok
          end
        end
      end

      assert {:ok, result} = Task.await(study_task)
      assert [%{scenario_id: :a}] = result.trajectory_results
      assert [%{scenario_index: 1, error: {:task_exit, {:nodedown, ^remote}}}] = result.errors
      path = ResultArtifact.write_json!(ResultArtifact.build(result), Path.join(dir, "lost.json"))
      assert {:ok, %{"execution_report" => report}} = ResultArtifact.resume_check(path)
      assert {:ok, %{scenario_indexes: [1]}} = Runner.failed_scenario_retry_plan(study, report)

      assert {:ok, retry} =
               Runner.retry_failed(study, report, task_supervisor: ScenarioSupervisor)

      assert [%{scenario_id: :b, node: survivor}] = retry.trajectory_results
      assert survivor == node()
      assert retry.errors == []
    after
      stop_peer(peer)
      cleanup.()
    end
  end

  defp await_launch(supervisor, deadline) do
    {:messages, messages} = :erpc.call(node(supervisor), Process, :info, [supervisor, :messages])

    unless Enum.any?(messages, &match?({:"$gen_call", _, {:start_task, _, _, _}}, &1)) do
      assert System.monotonic_time(:millisecond) < deadline
      await_launch(supervisor, deadline)
    end
  end

  defp start_peer do
    with {:ok, stop_node?} <- ensure_distributed_node(),
         {:ok, peer, peer_node} <- start_peer_node() do
      case prepare_peer(peer, peer_node) do
        :ok ->
          {:ok, peer, peer_node, fn -> if stop_node?, do: Node.stop() end}

        {:error, reason} ->
          stop_peer(peer)
          if stop_node?, do: Node.stop()
          {:skip, reason}
      end
    else
      {:error, reason} -> {:skip, reason}
      {:skip, reason} -> {:skip, reason}
    end
  end

  defp ensure_distributed_node do
    if Node.alive?() do
      {:ok, false}
    else
      node_name = :"orbital_dynamics_test_#{System.unique_integer([:positive])}"

      case Node.start(node_name, :shortnames) do
        {:ok, _pid} -> {:ok, true}
        {:error, reason} -> {:skip, reason}
      end
    end
  catch
    :exit, reason -> {:skip, reason}
  end

  defp start_peer_node do
    peer_name = :"orbital_dynamics_peer_#{System.unique_integer([:positive])}"

    case :peer.start_link(%{name: peer_name, connection: :standard_io}) do
      {:ok, peer, peer_node} -> {:ok, peer, peer_node}
      {:error, reason} -> {:error, reason}
    end
  catch
    :exit, reason -> {:error, reason}
  end

  defp prepare_peer(peer, peer_node) do
    # Distribution can be unavailable on a host (e.g. the short hostname resolves to an address
    # peers cannot reach); skip rather than crash, as for the other distribution prerequisites.
    if Node.connect(peer_node) do
      :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])

      case :peer.call(peer, Application, :ensure_all_started, [:orbital_dynamics]) do
        {:ok, _apps} -> :ok
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, {:node_connect_failed, peer_node}}
    end
  rescue
    error in ErlangError -> {:error, error.original}
  catch
    :exit, reason -> {:error, reason}
  end

  defp stop_peer(peer) do
    :peer.stop(peer)
  catch
    :exit, _reason -> :ok
  end

  defp scenario(id, earth) do
    Scenario.new!(id, Spacecraft.new!(:"sat_#{id}", 250.0), state({7_000.0, 0.0, 0.0}, earth),
      duration_s: 120.0,
      output_step_s: 60.0,
      central_body: earth
    )
  end

  defp state(position_km, earth) do
    velocity_km_s = :math.sqrt(earth.mu_km3_s2 / 7_000.0)

    StateVector.new!(
      position_km,
      {0.0, velocity_km_s, 0.0},
      Epoch.new!(0.0, :tdb),
      Frame.earth_inertial_j2000()
    )
  end
end
