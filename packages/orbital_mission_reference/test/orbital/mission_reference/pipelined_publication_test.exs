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
      opportunity_spool_bytes: 32_000_000,
      output_bytes: 32_000_000,
      replay_evaluations: 2_000_000
    }
  end

  test "an unusable report sink fails before the reference adapter prepares assets" do
    for options <- [
          [report_sink: :bad],
          [report_sink: {:gzip, nil}],
          [report_sink: fn _ -> :ok end, shared_demand: %{mode: :bounded}]
        ] do
      assert_raise ArgumentError, ~r/report_sink requires/, fn ->
        Reference.run_profiled(%{}, %{}, options)
      end
    end
  end

  test "failed preparation settles preceding spacecraft and releases the store and workers" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 2)
    mission = put_in(mission, ["assets", Access.at(2), "resource_budgets"], :invalid)

    delivered = fn batch ->
      registry =
        Enum.find(:ets.all(), fn t ->
          :ets.info(t, :owner) == self() and :ets.info(t, :name) == :prepared_spacecraft
        end)

      table = :ets.lookup_element(registry, batch["asset_id"], 3)
      {:monitors, monitors} = Process.info(self(), :monitors)
      send(self(), {:delivered, batch["asset_id"], registry, Path.dirname(table.path), monitors})
      :ok
    end

    {:monitors, initial} = Process.info(self(), :monitors)

    assert {:error, {:invalid_mission_analysis, reason}} =
             Reference.run_profiled(mission, study,
               admission: %{budget() | workers: 4},
               include_samples: false,
               refined_screen: true,
               discovery_sink: delivered
             )

    assert reason =~ "resource budgets"
    assert_receive {:delivered, "demo-1", registry, path, monitors}
    assert_receive {:delivered, "demo-2", ^registry, ^path, _}
    refute_received {:delivered, _, _, _, _}
    assert :ets.info(registry) == :undefined
    refute File.exists?(path)
    assert Enum.all?(monitors -- initial, fn {:process, pid} -> not Process.alive?(pid) end)
  end

  test "spool exhaustion names the same first unreservable byte at every worker count" do
    {m, s} = ConstellationScaling.fleet_inputs!("illumination", 6, 2)

    for workers <- [1, 2, 4] do
      assert {:error,
              {:admission_rejected,
               %Admission.Rejection{
                 budget: :spool_bytes,
                 scope: :mission,
                 unit: :bytes,
                 required: 1025,
                 limit: 1024,
                 stage: :preflight
               }}} =
               Reference.run_profiled(m, s,
                 admission: %{budget() | spool_bytes: 1024, workers: workers},
                 include_samples: false,
                 refined_screen: true,
                 discovery_sink: :summary
               )
    end
  end

  @tag :tmp_dir
  test "gzip charges exact compressed bytes through its final trailer", %{tmp_dir: dir} do
    path = Path.join(dir, "report.gz")

    raw = %{
      "format" => "mission_analysis.v1",
      "opportunity_search" => %{},
      "opportunities" => [
        %{"id" => "a", "window_evidence" => %{"entries" => Enum.to_list(1..2000)}}
      ],
      "activities" => [],
      "selection_decisions" => [%{"opportunity_id" => "a"}]
    }

    {expected, nil} = ReportStream.finish(raw, &Function.identity/1, nil, nil)

    save = fn budget ->
      File.open!(path, [:write], fn io ->
        ReportStream.finish(raw, &Function.identity/1, {:gzip, &IO.binwrite(io, &1)}, budget)
      end)
    end

    {manifest, n} = save.(budget())
    assert manifest["report_stream"]["bytes"] == n
    assert n == File.stat!(path).size
    assert ReportStream.read!(path) == expected
    File.write!(path, binary_part(File.read!(path), 0, n - 1))
    assert_raise ArgumentError, ~r/gzip report trailer/, fn -> ReportStream.read!(path) end
    r = assert_raise Admission.Rejection, fn -> save.(%{budget() | output_bytes: n - 1}) end
    assert r.required == n
    assert r.stage == :output
    assert File.stat!(path).size < n
    assert_raise ArgumentError, ~r/missing report trailer/, fn -> ReportStream.read!(path) end
  end

  @tag :tmp_dir
  test "published rows and rolling-horizon checkpoints reproduce whole-fleet planning", %{
    tmp_dir: directory
  } do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 4)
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
  test "partitioned shared-demand reports preserve decisions, evidence and replay", %{
    tmp_dir: directory
  } do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    sites =
      Map.new(mission["requests"], &{&1["target"]["id"], %{"priority" => 1, "demand_s" => 40}})

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      shared_demand: %{sites: sites, site_change_s: 2, workers: 4}
    ]

    control =
      Reference.run!(
        mission,
        study,
        opts ++ [discovery_workers: 1, sparse_grid_budget: 2_000_000]
      )

    assert control["opportunities"] != []

    for workers <- [1, 4] do
      path = Path.join(directory, "shared-#{workers}.gz")

      {manifest, stats} =
        File.open!(path, [:write], fn io ->
          Reference.run_profiled!(
            mission,
            study,
            opts ++
              [
                admission: %{budget() | workers: workers},
                report_sink: {:gzip, &IO.binwrite(io, &1)}
              ]
          )
        end)

      assert manifest["report_stream"]["bytes"] == File.stat!(path).size
      assert stats["opportunity_spool_bytes"] > 0
      assert stats["retained_bytes"] <= budget().retained_bytes
      assert ReportStream.read!(path) == control
    end
  end

  test "gzip publication returns the resident rejection and releases the partition file" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    sites =
      Map.new(mission["requests"], &{&1["target"]["id"], %{"priority" => 1, "demand_s" => 40}})

    controls = [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      shared_demand: %{sites: sites, site_change_s: 2, workers: 1},
      report_sink: {:gzip, fn _ -> :ok end}
    ]

    envelope = %{budget() | workers: 1}
    {:ok, _, stats} = Reference.run_profiled(mission, study, controls ++ [admission: envelope])
    peak = stats["retained_bytes"]

    task =
      Task.async(fn ->
        receive do: (:start -> :ok)

        Reference.run_profiled(
          mission,
          study,
          controls ++ [admission: %{envelope | retained_bytes: peak - 1}]
        )
      end)

    # Capture this run's raw file path without depending on other tests' scratch directories.
    session = :trace.session_create(:partition_publication, self(), [])

    try do
      spec = [{[:"$1", [:raw, :binary, :read, :write], :_], [], [{:message, :"$1"}]}]
      :trace.function(session, {File, :open!, 3}, spec, [:local])
      :trace.process(session, task.pid, true, [:call, :arity])
      send(task.pid, :start)

      assert {:error,
              {:admission_rejected,
               %Admission.Rejection{
                 budget: :retained_bytes,
                 stage: :output,
                 required: ^peak
               }}} = Task.await(task, 10_000)

      pid = task.pid
      assert_receive {:trace, ^pid, :call, {File, :open!, 3}, path}
      assert Path.basename(path) == "partitions"
      refute File.exists?(Path.dirname(path))
    after
      :trace.session_destroy(session)
    end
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

  test "caller death stops the supervised preparer before its store is removed" do
    parent = self()

    {owner, monitor} =
      spawn_monitor(fn ->
        TrajectoryBlocks.with_store(fn path, supervisor ->
          TrajectoryBlocks.prepare!(supervisor, fn ->
            File.open!(Path.join(path, "anchors"), [:write], fn file ->
              :ok = IO.binwrite(file, "partial")
              send(parent, {:writing, path, self()})
              Process.sleep(:infinity)
            end)
          end)
        end)
      end)

    assert_receive {:writing, path, writer}
    watch = Process.monitor(writer)
    Process.exit(owner, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^owner, :killed}
    assert_receive {:DOWN, ^watch, :process, ^writer, _}
    assert_store_removed(path)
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

    assert_store_removed(path)
  end

  defp assert_store_removed(path) do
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
