defmodule OrbitalDynamics.StudyCheckpointTest do
  use ExUnit.Case, async: true

  alias Orbital.Foundation.CentralBody
  alias Orbital.Foundation.Epoch
  alias Orbital.Foundation.Frame
  alias Orbital.Astro.Scenario
  alias Orbital.Astro.ScenarioRunner
  alias Orbital.Foundation.Spacecraft
  alias Orbital.Foundation.StateVector
  alias Orbital.Studies.Study
  alias Orbital.Studies.Checkpoint, as: StudyCheckpoint

  alias Orbital.PropagatorsNx.TwoBodyNxCompiled

  test "rejects checkpoint corruption and duplicate, missing, or mismatched rows" do
    unique = System.unique_integer([:positive])
    source_path = checkpoint_path(unique, "source")

    variant_names = [
      "content",
      "null",
      "payload",
      "invalid_term",
      "entry_hash",
      "duplicate",
      "missing",
      "mismatched",
      "manifest"
    ]

    variant_paths = Map.new(variant_names, &{&1, checkpoint_path(unique, &1)})

    on_exit(fn ->
      File.rm(source_path)
      Enum.each(variant_paths, fn {_name, path} -> File.rm(path) end)
    end)

    study = checkpoint_study()
    opts = run_opts(unique)

    assert {:ok, _result_set} =
             Orbital.Studies.Runner.run(
               study,
               Keyword.put(opts, :checkpoint, %{path: source_path, mode: :create})
             )

    checkpoint = source_path |> File.read!() |> :json.decode()
    assert checkpoint["completed_scenario_count"] == 3
    assert checkpoint["write_sequence"] == 2

    # The checkpoint file is a `study_checkpoint.v2` artifact (spec in orbital_studies).
    Orbital.Artifact.TestHelpers.assert_valid_artifact(checkpoint,
      contract: "study_checkpoint.v2"
    )

    refute Orbital.Artifact.TestHelpers.valid_artifact?(Map.delete(checkpoint, "identity"),
             contract: "study_checkpoint.v2"
           )

    content_corruption = Map.put(checkpoint, "content_sha256", String.duplicate("0", 64))
    write_checkpoint!(variant_paths["content"], content_corruption)

    assert {:error, {:checkpoint_content_hash_mismatch, _expected, _actual}} =
             resume(study, opts, variant_paths["content"])

    null_entry =
      checkpoint
      |> put_in(["completed_scenarios", Access.at(0)], :null)
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["null"], null_entry)

    assert {:error, {:invalid_checkpoint_entry, 0}} =
             resume(study, opts, variant_paths["null"])

    payload_corruption =
      checkpoint
      |> update_in(["completed_scenarios", Access.at(0), "payload"], fn payload ->
        {:ok, decoded} = Base.decode64(payload)
        <<first, rest::binary>> = decoded
        Base.encode64(<<Bitwise.bxor(first, 1), rest::binary>>)
      end)
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["payload"], payload_corruption)

    assert {:error, {:checkpoint_entry_hash_mismatch, 0, _expected, _actual}} =
             resume(study, opts, variant_paths["payload"])

    invalid_term_payload = "corrupt external term payload"

    invalid_term =
      checkpoint
      |> update_in(["completed_scenarios", Access.at(0)], fn entry ->
        entry
        |> Map.put("payload", Base.encode64(invalid_term_payload))
        |> Map.put("payload_sha256", sha256(invalid_term_payload))
      end)
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["invalid_term"], invalid_term)

    assert {:error, {:checkpoint_entry_invalid_term, 0, _message}} =
             resume(study, opts, variant_paths["invalid_term"])

    entry_hash_corruption =
      checkpoint
      |> update_in(["completed_scenarios", Access.at(0), "payload_sha256"], fn _hash ->
        String.duplicate("0", 64)
      end)
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["entry_hash"], entry_hash_corruption)

    assert {:error, {:checkpoint_entry_hash_mismatch, 0, _expected, _actual}} =
             resume(study, opts, variant_paths["entry_hash"])

    [first | rest] = checkpoint["completed_scenarios"]

    duplicate =
      checkpoint
      |> Map.put("completed_scenarios", [first, first | rest])
      |> Map.put("completed_scenario_count", 4)
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["duplicate"], duplicate)

    assert {:error, {:duplicate_checkpoint_scenario_index, 0}} =
             resume(study, opts, variant_paths["duplicate"])

    missing =
      checkpoint
      |> update_in(["completed_scenarios", Access.at(0)], &Map.delete(&1, "payload"))
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["missing"], missing)

    assert {:error, {:checkpoint_entry_missing_fields, 0, ["payload"]}} =
             resume(study, opts, variant_paths["missing"])

    mismatched =
      checkpoint
      |> put_in(["completed_scenarios", Access.at(0), "scenario_id"], "wrong-scenario")
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["mismatched"], mismatched)

    assert {:error, {:checkpoint_entry_scenario_id_mismatch, 0, "checkpoint_1", "wrong-scenario"}} =
             resume(study, opts, variant_paths["mismatched"])

    missing_manifest_row =
      checkpoint
      |> update_in(["identity", "scenario_manifest"], &Enum.drop(&1, -1))
      |> seal_checkpoint()

    write_checkpoint!(variant_paths["manifest"], missing_manifest_row)

    assert {:error, {:checkpoint_identity_mismatch, "scenario_manifest", _expected, _actual}} =
             resume(study, opts, variant_paths["manifest"])
  end

  @tag :tmp_dir
  test "v2 checks the seal, study, lock and implementation before reuse", %{tmp_dir: dir} do
    path = Path.join(dir, "study.json")
    study = checkpoint_study()
    opts = run_opts(12)

    assert {:ok, _} =
             Orbital.Studies.Runner.run(
               study,
               Keyword.put(opts, :checkpoint, %{path: path, mode: :create})
             )

    original = File.read!(path) |> :json.decode()
    assert original == seal_checkpoint(original)

    assert {:error, {:checkpoint_identity_mismatch, "study", _, _}} =
             resume(%{study | metadata: %{other: true}}, opts, path)

    for keys <- [
          ["datasets", "sha256"],
          ["implementation", "runtime", "otp_release"],
          ["implementation", "code", "orbital_astro"]
        ] do
      changed = put_in(original, ["identity" | keys], String.duplicate("0", 64))
      write_checkpoint!(path, seal_checkpoint(changed))
      field = if hd(keys) == "datasets", do: "datasets", else: Enum.join(keys, ".")
      assert {:error, {:checkpoint_identity_mismatch, ^field, _, _}} = resume(study, opts, path)
    end

    write_checkpoint!(path, %{
      original
      | "schema_contract" => "study_checkpoint.v1",
        "schema_version" => 1
    })

    assert {:error, {:unsupported_checkpoint_contract, "study_checkpoint.v1"}} =
             resume(study, opts, path)

    for {kind, value} <- [reference: make_ref(), pid: self(), function: &self/0] do
      invalid = %{study | propagator_opts: [custom: value]}

      assert {:error, {:unsupported_term, [:study, :propagator_opts, 0, 1], ^kind}} =
               resume(invalid, opts, path)
    end
  end

  test "concurrent checkpoint creators publish once without replacing the winner" do
    unique = System.unique_integer([:positive])
    checkpoint_path = checkpoint_path(unique, "concurrent_create")

    on_exit(fn ->
      File.rm(checkpoint_path)

      checkpoint_path
      |> Path.dirname()
      |> Path.join(Path.basename(checkpoint_path) <> ".tmp-*")
      |> Path.wildcard()
      |> Enum.each(&File.rm/1)
    end)

    parent = self()
    study = checkpoint_study()
    base_opts = run_opts(unique)

    start_creator = fn label, run_id ->
      Task.async(fn ->
        Orbital.Studies.Runner.run(
          study,
          base_opts
          |> Keyword.put(:run_id, run_id)
          |> Keyword.put(:checkpoint, %{path: checkpoint_path, mode: :create})
          |> Keyword.put(:checkpoint_initial_publish_test_hook, fn event ->
            send(parent, {:initial_checkpoint_ready, label, self(), event})

            receive do
              {:publish_initial_checkpoint, ^label} -> :ok
            end
          end)
        )
      end)
    end

    winner = start_creator.(:winner, "checkpoint-winner-#{unique}")
    loser = start_creator.(:loser, "checkpoint-loser-#{unique}")

    # Both linked tasks must reach fsync before either publishes. Let the
    # ExUnit deadline bound this barrier, and surface an early return directly.
    ready = fn %Task{pid: pid, ref: ref}, label ->
      receive do
        {:initial_checkpoint_ready, ^label, ^pid, event} ->
          assert %{
                   publication_mode: :create,
                   temporary_file_synced: true,
                   checkpoint_path: ^checkpoint_path
                 } = event

        {^ref, result} ->
          flunk("#{label} returned before publication: #{inspect(result)}")
      end
    end

    ready.(winner, :winner)
    ready.(loser, :loser)

    send(winner.pid, {:publish_initial_checkpoint, :winner})
    assert {:ok, _result_set} = Task.await(winner, 5_000)
    winner_checkpoint = File.read!(checkpoint_path)

    send(loser.pid, {:publish_initial_checkpoint, :loser})

    assert {:error, {:checkpoint_already_exists, ^checkpoint_path}} =
             Task.await(loser, 5_000)

    assert File.read!(checkpoint_path) == winner_checkpoint

    assert {:ok, _result_set} =
             resume(
               study,
               Keyword.put(base_opts, :run_id, "checkpoint-winner-#{unique}"),
               checkpoint_path
             )

    assert {:ok, _result_set} =
             resume(
               study,
               Keyword.put(base_opts, :run_id, "checkpoint-loser-#{unique}"),
               checkpoint_path
             )

    assert Path.wildcard(checkpoint_path <> ".tmp-*") == []
  end

  test "rejects stale manifest, model, and run-option identities before reuse" do
    unique = System.unique_integer([:positive])
    checkpoint_path = checkpoint_path(unique, "identity")
    on_exit(fn -> File.rm(checkpoint_path) end)

    study = checkpoint_study()
    opts = run_opts(unique)

    assert {:ok, created_result_set} =
             Orbital.Studies.Runner.run(
               study,
               Keyword.put(opts, :checkpoint, %{path: checkpoint_path, mode: :create})
             )

    created_artifact = Orbital.Studies.ResultArtifact.build(created_result_set)
    assert created_artifact.execution_report.assumptions.checkpoint_resume == false
    assert created_artifact.execution_report.assumptions.checkpoint_results_reused == false

    assert {:ok, resumed_result_set} = resume(study, opts, checkpoint_path)
    resumed_artifact = Orbital.Studies.ResultArtifact.build(resumed_result_set)
    checkpoint_plan = resumed_artifact.execution_report.execution_plan["checkpoint"]

    assert checkpoint_plan["reused_scenario_count"] == 3
    assert checkpoint_plan["run_scenario_count"] == 0
    assert resumed_artifact.execution_report.assumptions.checkpoint_resume == true
    assert resumed_artifact.execution_report.assumptions.checkpoint_results_reused == true

    assert {:ok, %{"schema_contract" => "result_artifact.v2"}} =
             resumed_artifact
             |> :json.encode()
             |> IO.iodata_to_binary()
             |> :json.decode()
             |> OrbitalDynamics.Schema.validate_artifact(contract: "result_artifact.v2")

    stale_manifest_opts =
      Keyword.put(opts, :manifest, %{
        path: opts[:manifest][:path],
        sha256: sha256("stale-manifest")
      })

    assert {:error, {:checkpoint_identity_mismatch, "manifest", _expected, _actual}} =
             resume(study, stale_manifest_opts, checkpoint_path)

    stale_model = %{study | propagator_opts: [max_step_s: 5.0]}

    assert {:error, {:checkpoint_identity_mismatch, "model", _expected, _actual}} =
             resume(stale_model, opts, checkpoint_path)

    assert {:ok, _} =
             resume(
               study,
               Keyword.merge(opts, max_concurrency: 1, task_chunk_size: 1),
               checkpoint_path
             )

    stale_options = Keyword.put(opts, :timeout, 60000)

    assert {:error, {:checkpoint_identity_mismatch, "run_options", _expected, _actual}} =
             resume(study, stale_options, checkpoint_path)

    assert {:error, {:checkpoint_already_exists, ^checkpoint_path}} =
             Orbital.Studies.Runner.run(
               study,
               Keyword.put(opts, :checkpoint, %{path: checkpoint_path, mode: :create})
             )
  end

  test "resumes missing checkpoint indexes exactly once without rerunning completed indexes" do
    unique = System.unique_integer([:positive])
    checkpoint_path = checkpoint_path(unique, "exact_once")
    uninterrupted_path = checkpoint_path(unique, "uninterrupted")

    on_exit(fn ->
      File.rm(checkpoint_path)
      File.rm(uninterrupted_path)
    end)

    scenario_count = 4
    study = checkpoint_study(scenario_count)
    identity_inputs = checkpoint_identity(unique)
    first_counter = :counters.new(scenario_count, [])

    assert {:error, {:checkpoint_test_interruption, :planned_after_first_chunk}} =
             StudyCheckpoint.execute(
               study,
               %{path: checkpoint_path, mode: :create},
               identity_inputs,
               2,
               counted_checkpoint_chunk(first_counter),
               test_hook: fn event ->
                 assert event.completed_scenario_indexes == [0, 1]
                 assert event.published_completed_scenario_count == 2
                 {:error, :planned_after_first_chunk}
               end
             )

    assert counter_values(first_counter, scenario_count) == [1, 1, 0, 0]

    partial_checkpoint = checkpoint_path |> File.read!() |> :json.decode()
    assert partial_checkpoint["completed_scenario_count"] == 2

    assert Enum.map(partial_checkpoint["completed_scenarios"], & &1["scenario_index"]) == [
             0,
             1
           ]

    resume_counter = :counters.new(scenario_count, [])

    assert {:ok, resumed_results, resume_provenance} =
             StudyCheckpoint.execute(
               study,
               %{path: checkpoint_path, mode: :resume},
               identity_inputs,
               2,
               counted_checkpoint_chunk(resume_counter)
             )

    assert counter_values(resume_counter, scenario_count) == [0, 0, 1, 1]
    assert Enum.map(resumed_results, & &1.scenario_index) == [0, 1, 2, 3]
    assert resume_provenance.checkpoint_mode == "resume"
    assert resume_provenance.reused_scenario_count == 2
    assert resume_provenance.run_scenario_count == 2
    assert resume_provenance.reused_scenario_indexes == [0, 1]
    assert resume_provenance.run_scenario_indexes == [2, 3]
    assert resume_provenance.completed_scenario_count == 4
    assert resume_provenance.completed_chunk_count == 2
    assert resume_provenance.run_completed_chunk_count == 1
    assert resume_provenance.distributed_recovery == false
    assert resume_provenance.batch_recovery == false
    assert resume_provenance.persistent_queue == false
    assert resume_provenance.automatic_retry == false

    completed_resume_counter = :counters.new(scenario_count, [])

    assert {:ok, completed_resume_results, completed_resume_provenance} =
             StudyCheckpoint.execute(
               study,
               %{path: checkpoint_path, mode: :resume},
               identity_inputs,
               2,
               counted_checkpoint_chunk(completed_resume_counter)
             )

    assert counter_values(completed_resume_counter, scenario_count) == [0, 0, 0, 0]

    assert checkpoint_result_semantics(completed_resume_results) ==
             checkpoint_result_semantics(resumed_results)

    assert completed_resume_provenance.reused_scenario_count == 4
    assert completed_resume_provenance.run_scenario_count == 0
    assert completed_resume_provenance.reused_scenario_indexes == [0, 1, 2, 3]
    assert completed_resume_provenance.run_scenario_indexes == []
    assert completed_resume_provenance.run_completed_chunk_count == 0

    uninterrupted_counter = :counters.new(scenario_count, [])

    assert {:ok, uninterrupted_results, uninterrupted_provenance} =
             StudyCheckpoint.execute(
               study,
               %{path: uninterrupted_path, mode: :create},
               identity_inputs,
               2,
               counted_checkpoint_chunk(uninterrupted_counter)
             )

    assert counter_values(uninterrupted_counter, scenario_count) == [1, 1, 1, 1]

    assert checkpoint_result_semantics(resumed_results) ==
             checkpoint_result_semantics(uninterrupted_results)

    assert uninterrupted_provenance.checkpoint_mode == "create"
    assert uninterrupted_provenance.reused_scenario_count == 0
    assert uninterrupted_provenance.run_scenario_count == 4
    assert uninterrupted_provenance.run_scenario_indexes == [0, 1, 2, 3]
  end

  test "rejects distributed, batch, retry, and identity-free checkpoint modes" do
    unique = System.unique_integer([:positive])
    checkpoint_path = checkpoint_path(unique, "unsupported")
    on_exit(fn -> File.rm(checkpoint_path) end)

    study = checkpoint_study()
    opts = run_opts(unique)
    checkpoint = %{path: checkpoint_path, mode: :create}

    assert {:error, {:unsupported_checkpoint_mode, :task_supervisors}} =
             Orbital.Studies.Runner.run(
               study,
               opts ++
                 [
                   checkpoint: checkpoint,
                   task_supervisors: [Orbital.Astro.ScenarioSupervisor]
                 ]
             )

    assert {:error, {:unsupported_checkpoint_mode, :distributed_task_supervisor}} =
             Orbital.Studies.Runner.run(
               study,
               opts ++
                 [
                   checkpoint: checkpoint,
                   task_supervisor: {Orbital.Astro.ScenarioSupervisor, node()}
                 ]
             )

    batch_study = %{
      study
      | propagator: TwoBodyNxCompiled,
        propagator_opts: [max_step_s: 10.0]
    }

    assert {:error, {:unsupported_checkpoint_mode, :batch_propagation}} =
             Orbital.Studies.Runner.run(
               batch_study,
               Keyword.put(opts, :checkpoint, checkpoint)
             )

    assert {:error, {:unsupported_checkpoint_mode, :failed_scenario_retry}} =
             Orbital.Studies.Runner.run(
               study,
               opts ++ [checkpoint: checkpoint, scenario_indexes: [0, 1, 2]]
             )

    assert {:error, {:unsupported_checkpoint_mode, :failed_scenario_retry}} =
             Orbital.Studies.Runner.run(
               study,
               opts ++ [checkpoint: checkpoint, retry_plan: %{mode: "failed_scenario_retry"}]
             )

    assert {:error, {:checkpoint_identity_required, :manifest}} =
             Orbital.Studies.Runner.run(study, checkpoint: checkpoint)
  end

  defp resume(study, opts, path) do
    Orbital.Studies.Runner.run(
      study,
      Keyword.put(opts, :checkpoint, %{path: path, mode: :resume})
    )
  end

  defp run_opts(unique) do
    [
      manifest: %{
        path: Path.join(System.tmp_dir!(), "checkpoint_manifest_#{unique}.json"),
        sha256: sha256("manifest-#{unique}")
      },
      central_body: CentralBody.earth(),
      max_concurrency: 2,
      task_chunk_size: 2,
      run_id: "checkpoint-run-#{unique}"
    ]
  end

  defp checkpoint_identity(unique) do
    %{
      manifest: %{
        path: Path.join(System.tmp_dir!(), "checkpoint_manifest_#{unique}.json"),
        sha256: sha256("manifest-#{unique}")
      },
      model: %{propagator: :counted_checkpoint_chunk, version: 1},
      run_options: %{run_id: "checkpoint-exact-once-#{unique}"}
    }
  end

  defp checkpoint_study(scenario_count \\ 3) do
    earth = CentralBody.earth()

    scenarios =
      for scenario_number <- 1..scenario_count do
        scenario_id = "checkpoint_#{scenario_number}"

        Scenario.new!(
          scenario_id,
          Spacecraft.new!("sat_checkpoint_#{scenario_number}", 250.0),
          state(earth),
          duration_s: 120.0,
          output_step_s: 60.0,
          central_body: earth
        )
      end

    Study.new!(:checkpoint_contract, scenarios,
      outputs: [:trajectories],
      propagator_opts: [max_step_s: 10.0]
    )
  end

  defp counted_checkpoint_chunk(counter) do
    fn scenarios, indexes ->
      scenarios
      |> Enum.zip(indexes)
      |> Enum.map(fn {scenario, scenario_index} ->
        :counters.add(counter, scenario_index + 1, 1)

        %ScenarioRunner.Result{
          scenario_id: scenario.id,
          scenario_index: scenario_index,
          status: :ok,
          value: %{scenario_id: scenario.id, scenario_index: scenario_index},
          node: node()
        }
      end)
    end
  end

  defp counter_values(counter, count) do
    Enum.map(1..count, &:counters.get(counter, &1))
  end

  defp checkpoint_result_semantics(results) do
    Enum.map(results, fn result ->
      %{
        scenario_id: result.scenario_id,
        scenario_index: result.scenario_index,
        status: result.status,
        value: result.value
      }
    end)
  end

  defp state(earth) do
    StateVector.new!(
      {7_000.0, 0.0, 0.0},
      {0.0, :math.sqrt(earth.mu_km3_s2 / 7_000.0), 0.0},
      Epoch.new!(0.0, :tdb),
      Frame.earth_inertial_j2000()
    )
  end

  defp checkpoint_path(unique, name),
    do: Path.join(System.tmp_dir!(), "orbital_dynamics_checkpoint_#{unique}_#{name}.json")

  defp write_checkpoint!(path, checkpoint) do
    json = checkpoint |> :json.encode() |> IO.iodata_to_binary()
    File.write!(path, json <> "\n")
  end

  defp seal_checkpoint(checkpoint) do
    body = Map.delete(checkpoint, "content_sha256")
    {:ok, sha} = Orbital.Artifact.CanonicalTerm.digest(body)
    Map.put(body, "content_sha256", sha)
  end

  defp sha256(content) do
    :crypto.hash(:sha256, content)
    |> Base.encode16(case: :lower)
  end
end
