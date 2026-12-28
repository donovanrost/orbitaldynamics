defmodule Orbital.MissionReference.AdmissionTest do
  use ExUnit.Case, async: true, group: Orbital.MissionReference.FleetReplay.discovery_group()

  alias Orbital.MissionAnalysis.Admission
  alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling, ReferenceMission}

  defp envelope do
    %Admission{
      workers: 2,
      batch_work: 100_000,
      spacecraft_work: 100_000,
      mission_work: 1_000_000,
      result_bytes: 16_000_000,
      retained_bytes: 16_000_000,
      spool_bytes: 16_000_000,
      opportunity_spool_bytes: 16_000_000,
      output_bytes: 32_000_000,
      replay_evaluations: 1_000_000
    }
  end

  defp run(mission, study, budget, sink \\ :summary) do
    Reference.run_profiled(mission, study,
      admission: budget,
      include_samples: false,
      refined_screen: true,
      discovery_sink: sink
    )
  end

  test "site references preserve independent windows and reject ambiguous locations" do
    {referenced, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 2, 2)
    assert length(referenced["sites"]) == 2
    inline = ReferenceMission.resolve_sites!(referenced)
    [a, b, c, d] = inline["requests"]
    assert a["target"] == b["target"]
    assert c["target"] == d["target"]
    assert b["starts_at_s"] == a["starts_at_s"] + 1
    assert {:ok, report, _} = run(referenced, study, envelope())
    assert length(report["requests"]) == 4

    assert_raise ArgumentError, ~r/unknown site/, fn ->
      ReferenceMission.resolve_sites!(put_in(referenced, ["sites"], []))
    end

    assert_raise ArgumentError, ~r/conflicting inline target/, fn ->
      ReferenceMission.resolve_sites!(
        Map.put(inline, "sites", [%{a["target"] | "latitude_deg" => 20}])
      )
    end
  end

  test "more than two thousand requests at fewer sites reach typed spool admission" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 1001, 2)
    assert length(mission["requests"]) == 2002
    assert length(mission["sites"]) == 1001

    assert {:error, {:admission_rejected, %{budget: :spool_bytes, limit: 1, required: 2}}} =
             run(mission, study, %{envelope() | spool_bytes: 1})
  end

  test "each exhausted resource reports the responsible operation and attempted charge" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    for {field, stage, unit} <- [
          {:batch_work, :discovery, :grid_samples},
          {:spacecraft_work, :discovery, :grid_samples},
          {:mission_work, :discovery, :grid_samples},
          {:result_bytes, :discovery, :bytes},
          {:retained_bytes, :discovery, :bytes},
          {:opportunity_spool_bytes, :discovery, :bytes},
          {:spool_bytes, :preflight, :bytes},
          {:replay_evaluations, :replay, :evaluations},
          {:output_bytes, :output, :bytes}
        ] do
      budget = Map.replace!(envelope(), field, 1)

      failures =
        for workers <- [1, 2] do
          assert {:error, {:admission_rejected, %Admission.Rejection{} = r}} =
                   run(mission, study, %{budget | workers: workers})

          assert %{budget: ^field, stage: ^stage, unit: ^unit, limit: 1} = r
          assert r.required > r.limit
          if field == :opportunity_spool_bytes, do: assert(r.required == r.limit + 1)
          assert r.hint != ""

          assert (case field do
                    :batch_work -> match?({:batch, _, _}, r.scope)
                    :result_bytes -> match?({:batch, _, _}, r.scope)
                    :spacecraft_work -> match?({:spacecraft, _}, r.scope)
                    _ -> r.scope == :mission
                  end)

          r
        end

      assert Enum.uniq(failures) == [hd(failures)]
    end
  end

  test "a later spacecraft receives all available grants while the first spacecraft is busy" do
    alias Orbital.MissionAnalysis.SparseDiscovery.Worker
    test_pid = self()
    jobs = Enum.map(["a", "b"], &{%{id: &1}, node()})

    start = fn {asset, node} ->
      Worker.start(node, fn ->
        {for(i <- 1..if(asset.id == "a", do: 1, else: 4), do: {i, 1, 0}),
         fn i, _index ->
           send(test_pid, {:work, asset.id, i, self()})

           if asset.id == "a" and i == 1 do
             receive do
               :release -> :ok
             end
           end

           {:ok, {asset.id, i}}
         end}
      end)
    end

    for depth <- [2, :all] do
      task =
        Task.async(fn ->
          Worker.stream(jobs, 2, depth, start, fn _, costs, used -> used + length(costs) end)
          |> Enum.map(fn {:charged, {:ok, {:ok, result}}, _, _, _} -> result end)
        end)

      assert_receive {:work, "a", 1, slow}, 1000
      assert_receive {:work, "b", 1, _}, 1000
      assert_receive {:work, "b", 2, _}, 1000
      assert_receive {:work, "b", 3, _}, 1000

      if depth == :all do
        assert_receive {:work, "b", 4, _}, 1000
      else
        refute_receive {:work, "b", 4, _}, 30
      end

      send(slow, :release)
      assert Task.await(task) == [{"a", 1}, {"b", 1}, {"b", 2}, {"b", 3}, {"b", 4}]
    end
  end

  test "worker credits admit the exact encoded payload and stop before another pair" do
    alias Orbital.MissionAnalysis.SparseDiscovery
    asset = %{id: "sat"}
    requests = for i <- 1..3, do: %{id: "r#{i}"}
    scope = {:batch, asset.id, 0}

    analyze = fn request ->
      send(self(), {:searched, request.id})

      {:ok,
       %{
         "asset_id" => asset.id,
         "request_id" => request.id,
         "opportunities" => [%{"id" => request.id}]
       }, %{scene: :shared, fields: <<123::64>>}}
    end

    run = fn items, limit ->
      SparseDiscovery.analyze_batch(asset, items, :shared, :callback, {limit, scope}, analyze)
    end

    {:ok, id, rows, sessions, _} = run.(requests, 100_000)
    size = :erlang.external_size({id, rows, sessions})
    assert {:ok, ^id, ^rows, ^sessions, _} = run.(requests, size)
    {:ok, _, first, packed, _} = run.(Enum.take(requests, 1), size)
    first_size = :erlang.external_size({id, first, packed})
    for _ <- 1..7, do: assert_receive({:searched, _})
    r = assert_raise Admission.Rejection, fn -> run.(requests, first_size) end
    assert r.scope == scope and r.required > first_size
    assert_received {:searched, "r1"}
    assert_received {:searched, "r2"}
    refute_received {:searched, "r3"}
  end

  test "indexed admission accepts terrain heights and rejects a non-numeric height" do
    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 1, 2)
    [a, b] = mission["requests"]
    at_height = fn q, h -> put_in(q, ["target", "altitude_km"], h) end
    valid = %{mission | "requests" => [at_height.(a, -0.5), at_height.(b, 9)]}
    assert {:ok, report, _} = run(valid, study, envelope())
    assert length(report["requests"]) == 2

    invalid = %{mission | "requests" => [at_height.(a, "9")]}

    assert {:error, {:admission_rejected, %{budget: :unsupported_model, stage: :preflight}}} =
             run(invalid, study, envelope())
  end

  test "unsupported reference models fail before trajectory preparation" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    mission =
      Map.update!(mission, "requests", fn [first | rest] ->
        [%{first | "model" => "fixed_attitude", "target" => :null} | rest]
      end)

    assert {:error, {:admission_rejected, %{budget: :unsupported_model, stage: :preflight}}} =
             run(mission, study, envelope())
  end

  test "shared-demand worker count preserves the cumulative replay allowance" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"service" => %{"kind" => "time_at_target", "seconds" => 40}, "priority" => 1}}
      )

    opts = [include_samples: false, refined_screen: true, discovery_sink: :summary]

    results =
      for workers <- [1, 4] do
        shared = %{sites: sites, site_change_s: 2, workers: workers}
        controls = Keyword.put(opts, :shared_demand, shared)

        {:ok, _, times} =
          Reference.run_profiled(mission, study, [admission: envelope()] ++ controls)

        used = times["replay_evaluations"]
        assert used > 1

        assert {:error, {:admission_rejected, %{budget: :replay_evaluations, required: ^used}}} =
                 Reference.run_profiled(
                   mission,
                   study,
                   [admission: %{envelope() | replay_evaluations: used - 1}] ++ controls
                 )

        used
      end

    assert Enum.uniq(results) == [hd(results)]
  end

  test "reversed discovery preserves the serial compact report and exact replay charges" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)
    reversed = Map.update!(mission, "assets", &Enum.reverse/1)

    sites =
      Map.new(
        mission["requests"],
        &{&1["target"]["id"],
         %{"service" => %{"kind" => "time_at_target", "seconds" => 40}, "priority" => 1}}
      )

    options = fn workers ->
      [
        include_samples: false,
        refined_screen: true,
        discovery_sink: :summary,
        verification_sink: :compact_replay,
        shared_demand: %{sites: sites, site_change_s: 2, workers: workers}
      ]
    end

    # Compare all balances and geometry against serial discovery on this math build.
    serial =
      Reference.run!(mission, study, [admission: %{envelope() | workers: 1}] ++ options.(1))

    reports =
      for workers <- [1, 4] do
        budget = %{envelope() | workers: workers, result_bytes: 1_000_000}

        run = fn b ->
          Reference.run_profiled(reversed, study, [admission: b] ++ options.(workers))
        end

        assert {:ok, report, times} = run.(budget)
        assert times["discovery_overlap"] == "site_service_barrier"
        assert times["replay_evaluations"] == 24_512
        assert times["retained_bytes"] == 123_950

        assert {:error,
                {:admission_rejected,
                 %{budget: :retained_bytes, stage: :output, required: 123_950, limit: 123_949}}} =
                 run.(%{budget | retained_bytes: 123_949})

        assert {:error,
                {:admission_rejected, %{budget: :replay_evaluations, required: 2, limit: 1}}} =
                 run.(%{budget | replay_evaluations: 1})

        assert {:error,
                {:admission_rejected,
                 %{budget: :replay_evaluations, required: 24_512, limit: 24_511}}} =
                 run.(%{budget | replay_evaluations: 24_511})

        report
      end

    assert [first, second] = reports
    assert first === second
    assert comparable(first, reversed) === comparable(serial, mission)
  end

  # Provenance binds the input order. Discovery and tied decisions retain that
  # order too, so compare their complete rows as multisets across permutations.
  defp comparable(report, mission) do
    assert report["evidence_replay"]["mission_sha256"] ==
             Orbital.Artifact.Encoding.content_digest(mission)

    report
    |> update_in(["evidence_replay"], &Map.delete(&1, "mission_sha256"))
    |> update_in(["baseline_configuration", "assets"], &Enum.sort/1)
    |> update_in(["opportunities"], &Enum.sort/1)
    |> update_in(["selection_decisions"], &Enum.sort/1)
  end

  test "compact replay preserves cadences and first witnesses under one typed budget" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)
    opts = [include_samples: false, refined_screen: true, discovery_sink: :summary]

    {:ok, full, baseline} =
      Reference.run_profiled(mission, study, [admission: envelope()] ++ opts)

    compact = Keyword.put(opts, :verification_sink, :compact_replay)

    {:ok, report, times} =
      Reference.run_profiled(mission, study, [admission: envelope()] ++ compact)

    assert times["replay_evaluations"] == baseline["replay_evaluations"]

    for section <- ["resource_feasibility", "horizon_coverage"] do
      expected = full["attitude_planning"][section]
      actual = report["attitude_planning"][section]
      assert actual == omit_samples(expected)
    end

    raised = put_in(study, ["resources", "max_intervals_per_asset"], 200_000)

    assert_raise ArgumentError, ~r/resource budget/, fn ->
      Reference.run_profiled(mission, raised, [admission: envelope()] ++ opts)
    end

    assert {:error, {:invalid_mission_analysis, _}} =
             Reference.run_profiled(mission, raised, compact)

    assert {:error,
            {:admission_rejected,
             %{
               budget: :replay_evaluations,
               scope: :mission,
               stage: :replay,
               limit: 1,
               required: 2
             }}} =
             Reference.run_profiled(
               mission,
               raised,
               [admission: %{envelope() | replay_evaluations: 1}] ++ compact
             )
  end

  defp omit_samples(row) when is_map(row) do
    Map.new(row, fn
      {"samples", _} -> {"samples", []}
      {key, value} -> {key, omit_samples(value)}
    end)
  end

  defp omit_samples(rows) when is_list(rows), do: Enum.map(rows, &omit_samples/1)
  defp omit_samples(value), do: value

  test "callback output is charged before invoking the external sink" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)
    owner = self()

    sink = fn payload ->
      send(owner, {:delivery, payload["asset_id"]})
      :ok
    end

    assert {:error, {:admission_rejected, %{budget: :output_bytes}}} =
             run(mission, study, %{envelope() | output_bytes: 1}, sink)

    refute_received {:delivery, _}
    assert {:ok, _, %{"sink_output_bytes" => bytes}} = run(mission, study, envelope(), sink)
    assert bytes > 0

    for asset <- mission["assets"] do
      id = asset["id"]
      assert_receive {:delivery, ^id}
    end

    refute_received {:delivery, _}
  end

  test "a full-day checkpointed search preserves windows crossing two block joins" do
    mission = ReferenceMission.load!("priv/studies/small_constellation.json")
    study = ReferenceMission.load!("priv/studies/small_constellation_planning.json")
    [asset | _] = mission["assets"]
    requests = Enum.take(mission["requests"], 3)
    mission = %{mission | "assets" => [asset], "requests" => requests, "duration_s" => 86_400}

    study =
      study
      |> Map.drop(~w(resources path_constraints horizon))
      |> update_in(["attitude", "assets"], &Map.take(&1, [asset["id"]]))

    opts = [
      include_samples: false,
      refined_screen: true,
      discovery_sink: :summary,
      anchor_step_s: 1
    ]

    {:ok, dense, _} = Reference.run_profiled(mission, study, opts)
    budget = %{envelope() | spool_bytes: 1_000_000}

    {:ok, _, packed} =
      Reference.run_profiled(mission, study, opts ++ [time_blocks: true, admission: budget])

    # All three requests cover the same physical intervals.
    budget = %{budget | batch_work: div(packed["candidate_grid_samples"], length(requests))}

    {:ok, checkpointed, times} =
      Reference.run_profiled(mission, study, opts ++ [time_blocks: true, admission: budget])

    assert times["discovery_batches"] == length(requests)
    assert times["spool_bytes"] <= budget.spool_bytes
    assert checkpointed["opportunities"] === dense["opportunities"]
    assert length(checkpointed["opportunities"]) == length(requests)

    for window <- checkpointed["opportunities"] do
      assert window["starts_at_s"] == mission["epoch_s"] + 40.5
      assert window["ends_at_s"] == mission["epoch_s"] + 189.5
    end
  end

  test "a mission work ceiling carries through later spacecraft" do
    {mission, study} = ConstellationScaling.clustered_inputs!(6)
    assert {:ok, _, %{"candidate_grid_samples" => total}} = run(mission, study, envelope())

    assert {:error, {:admission_rejected, %{budget: :mission_work, required: ^total}}} =
             run(mission, study, %{envelope() | mission_work: total - 1})
  end
end
