Code.require_file("../../../examples/propagation_replay_consumer/ground.exs", __DIR__)

defmodule Orbital.Studies.PropagationReplayTest do
  use ExUnit.Case, async: true
  alias Orbital.Astro.{FrameTransform, Propagators.Numerical}
  alias Orbital.Events.{EventDetectors.AccessWindows, Events.Products}
  alias Orbital.Foundation.{Frame, Epoch, SurfaceSite}
  alias Orbital.Studies.{Runner, Study, ResultArtifact}

  defmodule Dated do
    @moduledoc false
    def id, do: "test.dated"
    def capabilities, do: %{}

    def propagate(sc, opts) do
      {_, forces, _} = PropagationReplay.inputs(sc.initial_state.epoch.seconds)
      Numerical.propagate(sc, forces, PropagationReplay.integrator(opts[:retain]))
    end
  end

  defp sites, do: [SurfaceSite.new!(:greenwich, 0, 0), SurfaceSite.new!(:north, 80, 0)]

  test "published terrestrial states, sampled service and refined edges agree with scalar references" do
    for origin <- [0, 820_497_600] do
      {sc, forces, sun} = PropagationReplay.inputs(origin)
      {_, tl} = PropagationReplay.timeline(origin)
      [events] = PropagationReplay.rows("events", origin)
      [first, last, rise, set, _, _, a, b, p, u, v, q | _] = events
      {:ok, tr} = Numerical.propagate(sc, forces, PropagationReplay.integrator())
      check_frames(tr.states, tl, origin)
      assert is_binary(tr.assumptions.dense_ephemeris.segments)
      {:ok, plain} = Numerical.propagate(sc, forces, PropagationReplay.integrator(0))
      assert plain.states === tr.states

      for source <- [plain, tr] do
        [station, north] = sites()
        opts = [earth_orientation: tl, ground_station: station]

        assert {:ok, [pass]} =
                 AccessWindows.detect(
                   source,
                   [boundary_refinement: :linear_sample_crossing] ++ opts
                 )

        assert pass.metadata.start_sample_index == first
        assert pass.metadata.end_sample_index == last
        assert_in_delta Epoch.to_seconds(pass.starts_at) - origin, rise, 1.0e-3
        assert_in_delta Epoch.to_seconds(pass.ends_at) - origin, set, 1.0e-3
        assert {:ok, [window]} = Products.access(source, [root_tolerance_s: 1.0e-6] ++ opts)
        assert_in_delta Epoch.to_seconds(window.starts_at) - origin, a, 1.0e-3
        assert_in_delta Epoch.to_seconds(window.ends_at) - origin, b, 1.0e-3
        assert {:ok, []} = Products.access(source, Keyword.put(opts, :ground_station, north))
      end

      assert {:ok, [event]} = Products.eclipse(tr, sun: sun, root_tolerance_s: 1.0e-6)

      assert [%{regime: :any_obscuration} = outer, %{regime: :umbra} = inner] =
               event.metadata.contacts

      for {x, y} <-
            Enum.zip([outer.starts_at_s, inner.starts_at_s, inner.ends_at_s, outer.ends_at_s], [
              p,
              u,
              v,
              q
            ]) do
        assert_in_delta x - origin, y, 1.0e-4
      end
    end
  end

  defp check_frames(states, tl, t) do
    epochs =
      for %{epoch: e} <- states,
          into: <<>>,
          do: <<e.seconds::signed-native-64, e.femtoseconds::signed-native-64>>

    data =
      for y <- states,
          x <- Tuple.to_list(y.position_km) ++ Tuple.to_list(y.velocity_km_s),
          into: <<>>,
          do: <<x::float-native>>

    assert {:ok, packed} =
             FrameTransform.states(
               data,
               {:tdb, epochs},
               Frame.earth_inertial_j2000(),
               Frame.itrf(),
               tl
             )

    expected = List.flatten(PropagationReplay.rows("frames", t))
    assert byte_size(packed) == length(expected) * 8

    actual = for <<x::float-native <- packed>>, do: x

    for {{x, y}, i} <- Enum.with_index(Enum.zip(actual, expected)) do
      assert_in_delta x, y, if(rem(i, 6) < 3, do: 2.0e-8, else: 2.0e-11)
    end
  end

  @tag :tmp_dir
  test "preserve manifest order and retry only the failed environmental arc", %{tmp_dir: dir} do
    for t <- [0, 820_497_600], retain <- [0, 4096], include <- [false, true] do
      {sc, _, sun} = PropagationReplay.inputs(t)
      {series, _} = PropagationReplay.timeline(t)

      fall = %{
        sc
        | id: :fall,
          initial_state: %{sc.initial_state | velocity_km_s: {-2.0, 0.0, 0.0}}
      }

      outputs =
        if include,
          do: [:trajectories, :access_windows, :eclipses],
          else: [:access_windows, :eclipses]

      study =
        Study.new!(:dated, [sc, fall],
          outputs: outputs,
          propagator: Dated,
          propagator_opts: [retain: retain]
        )

      opts = [ground_stations: sites(), earth_orientation: series, eclipse_positions: [sun: sun]]
      assert {:ok, result} = Runner.run(study, opts)
      assert [%{scenario_index: 1, stage: :propagation}] = result.errors
      assert length(result.trajectory_results) == if(include, do: 1, else: 0)
      assert Enum.sort(Enum.map(result.event_results, &length(&1.events))) == [0, 1, 1]
      artifact = ResultArtifact.build(result)
      path = ResultArtifact.write_json!(artifact, Path.join(dir, "dated.json"))
      assert {:ok, saved} = ResultArtifact.resume_check(path)
      assert saved === ResultArtifact.encode_value(artifact)
      report = saved["execution_report"]

      assert %{
               "status" => "completed_with_errors",
               "completed_scenario_count" => 1,
               "failed_scenario_count" => 1,
               "failed_scenarios" => [%{"scenario_index" => 1}]
             } = report

      assert {:ok, %{scenario_indexes: [1]}} = Runner.failed_scenario_retry_plan(study, report)
      assert {:ok, retry} = Runner.retry_failed(study, report, opts)
      assert retry.errors === result.errors
    end
  end
end
