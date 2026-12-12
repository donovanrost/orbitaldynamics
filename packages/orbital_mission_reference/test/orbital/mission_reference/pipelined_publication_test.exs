defmodule Orbital.MissionReference.PipelinedPublicationTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Admission, ReportStream}
  alias Orbital.MissionAnalysis.SparseDiscovery.Worker
  alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling, TrajectoryBlocks}

  defp budget do
    %Admission{
      workers: 2,
      batch_work: 100_000,
      mission_work: 2_000_000,
      result_bytes: 16_000_000,
      retained_bytes: 32_000_000,
      spool_bytes: 32_000_000,
      output_bytes: 32_000_000,
      replay_evaluations: 2_000_000
    }
  end

  @tag :tmp_dir
  test "published rows and rolling-horizon checkpoints reproduce whole-fleet planning", %{
    tmp_dir: directory
  } do
    {mission, study} = ConstellationScaling.distinct_inputs!(6, 4)
    mission = Map.update!(mission, "duration_s", &(&1 + 10))

    study =
      Map.put(study, "rolling_horizon", %{
        "provider" => "reference_j2",
        "sample_step_s" => 10,
        "max_samples_per_asset" => 100
      })

    common = [include_samples: false, refined_screen: true, discovery_sink: :summary]

    expected =
      Reference.run!(
        mission,
        study,
        common ++ [discovery_workers: 1, sparse_grid_budget: 2_000_000]
      )

    path = Path.join(directory, "final.jsonl")

    {manifest, times} =
      File.open!(path, [:write], fn io ->
        write = fn bytes -> :ok = IO.binwrite(io, bytes) end

        Reference.run_profiled!(
          mission,
          study,
          common ++ [admission: budget(), report_sink: write]
        )
      end)

    assert times["published_report_bytes"] == File.stat!(path).size

    assert manifest["report_stream"]["counts"]["opportunities"] ==
             length(expected["opportunities"])

    assert times["prepared_spacecraft"] == 6
    assert times["peak_prepared_outstanding"] in 1..2
    assert times["first_result_ms"] >= times["first_grant_ms"]
    assert ReportStream.read!(path) == expected
  end

  @tag :tmp_dir
  test "each frame requires an acknowledgement and fits the remaining output allowance", %{
    tmp_dir: directory
  } do
    report = %{
      "format" => "mission_analysis.v1",
      "opportunity_search" => :null,
      "activities" => [],
      "selection_decisions" => [],
      "opportunities" => Enum.map(1..128, &%{"id" => Integer.to_string(&1)})
    }

    path = Path.join(directory, "staged.partial")

    error =
      assert_raise Admission.Rejection, fn ->
        File.open!(path, [:write], fn io ->
          ReportStream.finish(
            report,
            &Function.identity/1,
            fn frame ->
              Process.sleep(1)
              IO.binwrite(io, frame)
            end,
            %{budget() | output_bytes: 230}
          )
        end)
      end

    assert error.stage == :output
    assert File.stat!(path).size in 1..230
    assert_raise ArgumentError, ~r/missing report trailer/, fn -> ReportStream.read!(path) end

    File.open!(path, [:write], fn io ->
      ReportStream.finish(report, &Function.identity/1, &IO.binwrite(io, &1), nil)
    end)

    File.write!(path, String.replace(File.read!(path), ~s("id":"1"), ~s("id":"2"), global: false))
    assert_raise ArgumentError, ~r/invalid report trailer/, fn -> ReportStream.read!(path) end
  end

  test "the first discovery grant precedes preparation of the rest of the window" do
    parent = self()
    jobs = for id <- ~w(a b c), do: {%{id: id}, node()}

    runner =
      Task.async(fn ->
        Worker.stream(
          jobs,
          3,
          1,
          fn {asset, target} ->
            if asset.id == "b" do
              send(parent, {:preparing_b, self()})
              receive do: (:continue -> :ok)
            end

            Worker.start(target, fn ->
              {[{:batch, 1, 0}],
               fn _, _ ->
                 send(parent, {:granted, asset.id})
                 {:ok, asset.id}
               end}
            end)
          end,
          fn _, _, used -> used + 1 end
        )
        |> Enum.to_list()
      end)

    assert_receive {:preparing_b, coordinator}
    assert_receive {:granted, "a"}
    send(coordinator, :continue)
    assert length(Task.await(runner)) == 3
  end

  test "caller death removes its store and stops a computing discovery worker" do
    parent = self()

    {owner, monitor} =
      spawn_monitor(fn ->
        TrajectoryBlocks.with_store(fn path ->
          File.touch!(Path.join(path, "anchors"))

          Worker.start(node(), fn ->
            send(parent, {:computing, path, self()})
            Process.sleep(:infinity)
          end)

          Process.sleep(:infinity)
        end)
      end)

    assert_receive {:computing, path, worker}
    watch = Process.monitor(worker)
    Process.exit(owner, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^owner, :killed}
    assert_receive {:DOWN, ^watch, :process, ^worker, _}

    assert Enum.reduce_while(1..100, false, fn _, _ ->
             if File.exists?(path),
               do:
                 (
                   Process.sleep(5)
                   {:cont, false}
                 ),
               else: {:halt, true}
           end)
  end
end
