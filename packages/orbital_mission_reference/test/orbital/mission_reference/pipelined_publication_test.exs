defmodule Orbital.MissionReference.PipelinedPublicationTest do
  use ExUnit.Case, async: true, group: Orbital.MissionReference.FleetReplay.discovery_group()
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
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 40}}}
      )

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
      published = ReportStream.read!(path)
      assert published["evidence_replay"]["native_batch_results"] == 0

      assert published
             |> Map.delete("evidence_replay")
             |> update_in(["sparse_discovery"], &Map.delete(&1, "native_batch_results")) ==
               control
    end
  end

  test "gzip publication returns the resident rejection and releases the partition file" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 40}}}
      )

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

      # ExUnit bounds the complete test. The rejection itself runs a second fleet replay.
      assert {:error,
              {:admission_rejected,
               %Admission.Rejection{
                 budget: :retained_bytes,
                 stage: :output,
                 required: ^peak
               }}} = Task.await(task, :infinity)

      pid = task.pid
      delivered = :trace.delivered(session, pid)

      receive do
        {:trace_delivered, ^pid, ^delivered} -> :ok
      end

      assert_received {:trace, ^pid, :call, {File, :open!, 3}, path}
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

    File.write!(
      path,
      String.replace(File.read!(path), ~s(["id"],"1"), ~s(["id"],"2"), global: false)
    )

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

  defp fleet do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"priority" => 1, "service" => %{"kind" => "time_at_target", "seconds" => 20}}}
      )

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      admission: budget(),
      verification_sink: :compact_replay,
      shared_demand: %{sites: sites, site_change_s: 2, workers: 2}
    ]

    {mission, study, opts}
  end

  @tag :tmp_dir
  test "shards preserve input order, real decisions and explicit evidence links", %{tmp_dir: dir} do
    {mission, study, opts} = fleet()
    mission = Map.update!(mission, "assets", &Enum.reverse/1)
    control = Reference.run!(mission, study, opts)
    path = Path.join(dir, "report")

    {manifest, stats} =
      Reference.run_profiled!(mission, study, [{:report_sink, {:directory, path}} | opts])

    assert stats["published_report_bytes"] ==
             Enum.sum(for file <- File.ls!(path), do: File.stat!(Path.join(path, file)).size)

    assert stats["published_report_bytes"] == manifest["report_stream"]["bytes"]
    assert ReportStream.read!(path) == control
    ids = ReportStream.reduce_opportunities!(path, [], &[&1["id"] | &2])
    {head, _, _} = ReportStream.read_file!(Path.join(path, "head.jsonl.gz"), :head)
    assert Enum.reverse(ids) == Enum.map(control["opportunities"], & &1["id"])

    assert Enum.uniq(Enum.map(control["opportunities"], & &1["asset_id"])) ==
             Enum.filter(Enum.map(mission["assets"], & &1["id"]), fn id ->
               Enum.any?(control["opportunities"], &(&1["asset_id"] == id))
             end)

    assert Enum.all?(
             head["selection_decisions"],
             &(&1["reason"] != "outside_shared_demand_route")
           )

    skipped = Enum.filter(control["opportunities"], &(&1["disposition"] == "outside_route"))
    assert skipped != []

    assert Enum.map(skipped, & &1["id"]) ==
             Enum.map(
               Enum.drop(control["selection_decisions"], length(head["selection_decisions"])),
               & &1["opportunity_id"]
             )

    assert Enum.any?(
             control["selection_decisions"],
             &match?(
               %{"on_demand" => true, "evidence_sha256" => <<_::binary-size(64)>>},
               &1["opportunity_evidence"]
             )
           )

    for row <- control["opportunities"] do
      assert Map.has_key?(row, "window_evidence") == row["disposition"] in ["booked", "proposed"]

      if row["window_evidence"] do
        assert Orbital.Artifact.Encoding.content_digest(row["window_evidence"]) ==
                 row["evidence_sha256"]
      end
    end
  end

  test "replay checks the original pair and source-window digest, without scheduling" do
    {mission, study, opts} = fleet()
    report = Reference.run!(mission, study, opts)
    rows = report["opportunities"]
    skipped = Enum.find(rows, &(&1["disposition"] == "outside_route"))
    assert skipped

    [first | _] =
      selected = Enum.uniq_by([skipped | Enum.reverse(rows)], & &1["asset_id"]) |> Enum.take(2)

    windows =
      Reference.window_evidence!(mission, study, opts, report["evidence_replay"], selected)

    for row <- selected do
      window = Map.fetch!(windows, row["id"])
      assert Orbital.Artifact.Encoding.content_digest(window) == row["evidence_sha256"]
      assert window["entry_margin_s"] == row["entry_margin_s"]
      assert window["exit_margin_s"] == row["exit_margin_s"]
    end

    assert_raise ArgumentError, ~r/replay inputs differ: mission_sha256/, fn ->
      Reference.window_evidence!(
        Map.put(mission, "mission_id", "altered"),
        study,
        opts,
        report["evidence_replay"],
        selected
      )
    end

    assert_raise ArgumentError, ~r/replay inputs differ: options/, fn ->
      Reference.window_evidence!(
        mission,
        study,
        Keyword.put(opts, :batch_scan, false),
        report["evidence_replay"],
        selected
      )
    end

    assert_raise ArgumentError, ~r/window evidence mismatch/, fn ->
      Reference.window_evidence!(mission, study, opts, report["evidence_replay"], [
        %{first | "evidence_sha256" => String.duplicate("a", 64)}
      ])
    end

    assert_raise ArgumentError, ~r/missing replayed/, fn ->
      Reference.window_evidence!(mission, study, opts, report["evidence_replay"], [
        %{first | "id" => "missing"}
      ])
    end
  end

  @tag :tmp_dir
  test "directory admission includes every wire byte and publishes the manifest last", %{
    tmp_dir: dir
  } do
    {mission, study, opts} = fleet()

    run = fn name, limit ->
      opts =
        Keyword.merge(opts,
          report_sink: {:directory, Path.join(dir, name)},
          admission: %{budget() | output_bytes: limit}
        )

      Reference.run_profiled(mission, study, opts)
    end

    assert {:ok, _, %{"published_report_bytes" => bytes}} = run.("base", budget().output_bytes)
    assert {:ok, _, %{"published_report_bytes" => ^bytes}} = run.("exact", bytes)
    head = File.stat!(Path.join(dir, "base/head.jsonl.gz")).size

    for n <- [bytes - 1, head + 1] do
      assert {:error, {:admission_rejected, %Admission.Rejection{budget: :output_bytes}}} =
               run.("failed", n)

      refute File.exists?(Path.join(dir, "failed/manifest.json"))
    end
  end

  @tag :tmp_dir
  test "the directory reader rejects reordered, missing, truncated or corrupt shards", %{
    tmp_dir: dir
  } do
    {mission, study, opts} = fleet()
    path = Path.join(dir, "report")
    Reference.run!(mission, study, Keyword.put(opts, :report_sink, {:directory, path}))
    file = Path.join(path, "manifest.json")
    manifest = File.read!(file) |> :json.decode()
    [first, second | rest] = manifest["shards"]

    for shards <- [
          [second, first | rest],
          [%{first | "weight" => first["weight"] + 1}, second | rest],
          [%{first | "sha256" => String.duplicate("0", 64)}, second | rest]
        ] do
      changed = Map.delete(%{manifest | "shards" => shards}, "sha256")

      File.write!(
        file,
        :json.encode(
          Map.put(changed, "sha256", Orbital.Artifact.Encoding.content_digest(changed))
        )
      )

      assert_raise ArgumentError, fn -> ReportStream.read!(path) end
    end

    File.write!(file, :json.encode(manifest))
    shard = Path.join(path, first["file"])
    data = File.read!(shard)
    File.write!(shard, binary_part(data, 0, byte_size(data) - 1))
    assert_raise ArgumentError, fn -> ReportStream.read!(path) end
    File.rm!(shard)
    assert_raise File.Error, fn -> ReportStream.read!(path) end
    File.rm!(file)
    assert_raise File.Error, fn -> ReportStream.read!(path) end
  end
end
