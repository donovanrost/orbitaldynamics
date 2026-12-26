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
