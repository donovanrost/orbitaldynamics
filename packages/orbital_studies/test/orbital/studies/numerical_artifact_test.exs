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

  @tag :tmp_dir
  test "compact summaries preserve dense queries and event evidence", ctx do
    assert {:ok, result} = Runner.run(ctx.study, ctx.opts)
    assert {:ok, events} = Runner.run(%{ctx.study | outputs: @events}, ctx.opts)
    assert result.errors == []
    assert result.event_results === events.event_results
    assert events.trajectory_results == []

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
