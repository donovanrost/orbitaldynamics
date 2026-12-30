defmodule Orbital.Studies.NumericalArtifactTest do
  use ExUnit.Case, async: true

  alias Orbital.Artifact.Encoding
  alias Orbital.Astro.{Scenario, StateCovariance}
  alias Orbital.Astro.Propagators.Numerical
  alias Orbital.Foundation.{Epoch, Frame, Matrix, Spacecraft, StateVector, SurfaceSite}
  alias Orbital.Studies.{ResultArtifact, Runner, Study, TestSupport.NumericalPropagator}

  @events [:access_windows, :target_visibility]

  setup do
    state =
      StateVector.new!(
        {7000.0, 0.0, 0.0},
        {0.0, 7.55, 0.0},
        Epoch.new!(0.0, :tdb),
        Frame.earth_inertial_j2000()
      )

    scenario =
      Scenario.new!(:arc, Spacecraft.new!(:sat, 250.0), state,
        duration_s: 6000.0,
        output_step_s: 60.0
      )

    study =
      Study.new!(:example, [scenario],
        outputs: [:trajectories | @events],
        propagator: NumericalPropagator,
        propagator_opts: [
          forces: [{Numerical.Gravity, []}],
          integrator: {Numerical.DOP853, [max_step_s: 60, retain_steps: 4096]}
        ]
      )

    opts = [
      ground_stations: [SurfaceSite.new!(:a, 0, 90), SurfaceSite.new!(:b, 0, 120)],
      targets: [SurfaceSite.new!(:target, 0, 110)]
    ]

    %{study: study, opts: opts, state: state}
  end

  defmodule FailSecond do
    def id, do: "fail_second"
    def capabilities, do: %{}
    def propagate(%{id: :second}, _opts), do: {:error, :fixture_failure}
    def propagate(scenario, opts), do: NumericalPropagator.propagate(scenario, opts)
  end

  @tag :tmp_dir
  test "mixed results retry only the failed source index regardless of output", ctx do
    polar = [
      ground_stations: [SurfaceSite.new!(:north, 90, 0)],
      targets: [SurfaceSite.new!(:south, -90, 0)]
    ]

    for outputs <- [@events, [:trajectories | @events]], opts <- [ctx.opts, polar] do
      study = mixed_study(ctx.study, outputs)
      assert {:ok, result} = Runner.run(study, opts)
      assert length(result.event_results) == if(opts == polar, do: 2, else: 3)

      assert Enum.sum(Enum.map(result.event_results, &length(&1.events))) ==
               if(opts == polar, do: 0, else: 3)

      assert length(result.trajectory_results) == if(:trajectories in outputs, do: 1, else: 0)

      artifact = ResultArtifact.build(result)
      path = ResultArtifact.write_json!(artifact, Path.join(ctx.tmp_dir, "mixed.json"))
      assert {:ok, saved} = ResultArtifact.resume_check(path)
      assert saved === ResultArtifact.encode_value(artifact)
      report = saved["execution_report"]

      assert %{
               "status" => "completed_with_errors",
               "completed_scenario_count" => 1,
               "failed_scenario_count" => 1,
               "failed_scenarios" => [%{"scenario_index" => 1, "scenario_id" => "second"}]
             } = report

      assert report["node_distribution"] == %{Atom.to_string(node()) => 2}
      assert {:ok, %{scenario_indexes: [1]}} = Runner.failed_scenario_retry_plan(study, report)
      assert {:ok, retry} = Runner.retry_failed(study, report, opts)
      assert [%{scenario_index: 1, error: :fixture_failure}] = retry.errors

      assert %{
               status: "failed",
               scenario_count: 1,
               completed_scenario_count: 0,
               failed_scenario_count: 1
             } = ResultArtifact.build(retry).execution_report
    end
  end

  test "one target event counts as one completion in either output mode", ctx do
    for outputs <- [[:target_visibility], [:trajectories, :target_visibility]] do
      assert {:ok, result} =
               Runner.run(%{ctx.study | outputs: outputs}, targets: ctx.opts[:targets])

      assert [%{events: [_]}] = result.event_results

      assert %{completed_scenario_count: 1, failed_scenario_count: 0} =
               ResultArtifact.build(result).execution_report
    end
  end

  test "a propagated scenario with multiple event failures fails once", ctx do
    burn =
      Orbital.Foundation.Maneuver.ImpulsiveBurn.new!(
        :trim,
        Epoch.add(ctx.state.epoch, 1111.125),
        {0.0, 0.001, 0.0},
        ctx.state.frame
      )

    for outputs <- [@events, [:trajectories | @events]] do
      study = mixed_study(ctx.study, outputs)
      [first, second] = study.scenarios
      study = %{study | scenarios: [%{first | maneuvers: [burn]}, second]}
      assert {:ok, result} = Runner.run(study, ctx.opts)
      artifact = ResultArtifact.build(result)
      assert Enum.map(artifact.errors, & &1["scenario_index"]) == [1, 0, 0, 0]
      assert artifact.errors === ResultArtifact.encode_value(result.errors)
      assert artifact.run["metadata"]["failure_count"] == 4
      report = artifact.execution_report
      assert report.status == "failed"
      assert report.completed_scenario_count == 0
      assert report.failed_scenario_count == 2
      assert report.node_distribution == %{Atom.to_string(node()) => 2}

      assert [
               %{scenario_index: 1, stage: "propagation"},
               %{scenario_index: 0, stage: "access_windows", error: "discontinuous_state_source"}
             ] =
               report.failed_scenarios

      assert {:ok, %{scenario_indexes: [0, 1]}} = Runner.failed_scenario_retry_plan(study, report)
      assert {:ok, retry} = Runner.retry_failed(study, report, ctx.opts)
      assert retry.errors == result.errors
    end
  end

  test "event rows and run metadata alone cannot establish completion", ctx do
    study = mixed_study(ctx.study, @events)
    assert {:ok, result} = Runner.run(study, ctx.opts)
    partial = Orbital.Studies.ResultSet.new!(Map.delete(result, :omitted_trajectories))
    report = ResultArtifact.build(partial).execution_report
    assert report.event_result_count == 3

    assert {:error, {:retry_scenario_count_accounting_mismatch, 2, 0, 1}} =
             Runner.failed_scenario_retry_plan(study, report)
  end

  test "unindexed errors match a unique propagation without inventing a retry index", ctx do
    assert {:ok, result} = Runner.run(%{ctx.study | outputs: @events}, ctx.opts)
    [row] = result.omitted_trajectories
    error = %{scenario_id: "arc", stage: :access_windows, error: :missing}
    result = %{result | errors: [error, error], omitted_trajectories: [%{row | node: :worker}]}
    report = ResultArtifact.build(result).execution_report
    assert report.completed_scenario_count == 0
    assert report.node_distribution == %{"worker" => 1}
    assert [failure] = report.failed_scenarios
    assert failure.node == "worker"
    refute Map.has_key?(failure, :scenario_index)

    other = %{row | scenario_index: 1, scenario_id: "arc"}
    ambiguous = %{result | omitted_trajectories: [row, other]}
    report = ResultArtifact.build(ambiguous).execution_report
    assert report.completed_scenario_count == 2
    assert report.failed_scenario_count == 1
  end

  @tag :tmp_dir
  test "resumed events-only runs count reused propagation on the local role", ctx do
    study = %{
      ctx.study
      | outputs: [:access_windows],
        propagator: Orbital.Astro.Propagators.TwoBody,
        propagator_opts: [max_step_s: 10.0]
    }

    path = Path.join(ctx.tmp_dir, "checkpoint.json")

    for mode <- [:create, :resume] do
      assert {:ok, result} =
               Runner.run(study,
                 checkpoint: %{path: path, mode: mode},
                 ground_stations: ctx.opts[:ground_stations],
                 manifest: %{sha256: String.duplicate("a", 64)},
                 batch_propagation: false
               )

      report = ResultArtifact.build(result).execution_report
      assert report.completed_scenario_count == 1
      assert report.failed_scenario_count == 0

      if mode == :resume do
        assert result.metadata.run["metadata"]["checkpoint"]["reused_scenario_count"] == 1
        assert report.node_distribution == %{"local" => 1}
      end
    end
  end

  defp mixed_study(study, outputs) do
    [first] = study.scenarios

    %{
      study
      | outputs: outputs,
        scenarios: [first, %{first | id: :second}],
        propagator: FailSecond
    }
  end

  @tag :tmp_dir
  test "compact summaries preserve dense queries and event evidence", ctx do
    assert {:ok, result} = Runner.run(ctx.study, ctx.opts)
    assert {:ok, events} = Runner.run(%{ctx.study | outputs: @events}, ctx.opts)
    assert result.errors == []
    assert result.event_results === events.event_results
    assert events.trajectory_results == []

    for run <- [result, events] do
      report = ResultArtifact.build(run).execution_report
      assert report.status == "completed"
      assert report.completed_scenario_count == 1
      assert report.failed_scenario_count == 0
      assert report.node_distribution == %{Atom.to_string(node()) => 1}
    end

    artifact = ResultArtifact.build(result)
    events_only = ResultArtifact.build(events)
    assert [_, _] = artifact.access_windows
    assert [_] = artifact.target_visibility_windows

    for key <- [:access_windows, :target_visibility_windows, :errors] do
      assert Map.fetch!(artifact, key) === Map.fetch!(events_only, key)
    end

    path = ResultArtifact.write_json!(artifact, Path.join(ctx.tmp_dir, "result.json"))
    assert {:ok, saved} = ResultArtifact.resume_check(path, study_id: ctx.study.id)
    assert saved === ResultArtifact.encode_value(artifact)
    assert [%{"assumptions" => summary}] = saved["trajectories"]
    [%{trajectory: trajectory}] = result.trajectory_results
    assumptions = trajectory.assumptions
    assert {:ok, sample} = Numerical.DenseEphemeris.at(assumptions.dense_ephemeris, 17.125)
    assert sample.epoch == Epoch.new!(17.125, :tdb)

    assert Encoding.encode_value(summary) ===
             Encoding.encode_value(
               Map.take(assumptions, [:descriptor, :forces, :integrator, :controller])
             )

    assert %{
             "integrator" => ["dop853", _],
             "controller" => %{"stats" => %{"max_h" => 60}},
             "forces" => [_],
             "descriptor" => %{"frame" => %{"name" => "eci_j2000"}}
           } = summary
  end

  test "covariance and state-only summaries describe the same numerical configuration", ctx do
    factor = Matrix.diagonal([0.01, 0.01, 0.01, 1.0e-5, 1.0e-5, 1.0e-5])
    assert {:ok, seed} = StateCovariance.new(ctx.state, {:factor, factor})
    study = %{ctx.study | outputs: [:trajectories]}

    covariance = %{
      study
      | propagator: Numerical.Covariance,
        propagator_opts: [seed: seed] ++ study.propagator_opts
    }

    [plain, with_covariance] =
      for run <- [study, covariance] do
        assert {:ok, result} = Runner.run(run)
        assert [row] = ResultArtifact.build(result).trajectories
        assert row.assumptions["controller"]["stats"]["max_h"] === 60
        row.assumptions
      end

    assert length(with_covariance["covariances"]) == 101

    for key <- ["descriptor", "forces", "integrator"] do
      assert Map.fetch!(plain, key) === Map.fetch!(with_covariance, key)
    end
  end
end
