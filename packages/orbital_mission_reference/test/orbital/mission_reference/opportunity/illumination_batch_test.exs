defmodule Orbital.MissionReference.Opportunity.IlluminationBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Reflector.Models.Illumination

  setup_all do
    if stale = System.get_env("ORBITAL_TEST_STALE_ILLUMINATION_NIF") do
      assert_raise MatchError, fn -> Illumination.Native.load!(stale) end
      refute Illumination.Native.available()
    end

    if path = System.get_env("ORBITAL_TEST_ILLUMINATION_NIF"), do: Illumination.Native.load!(path)
    :ok
  end

  if System.get_env("ORBITAL_TEST_ILLUMINATION_NIF") do
    defp retained(asset, q, scene, refinement, policy) do
      Orbital.MissionAnalysis.discovery_pair(asset, q, scene, 30, refinement, policy)
      |> Orbital.MissionAnalysis.SparseDiscovery.retain(:summary)
    end

    test "the fused screen and batch search agree with independent full-day proofs and compact search" do
      alias Orbital.MissionAnalysis.{Screening, WindowRefinement}
      alias Orbital.MissionAnalysis.Opportunity.{Policy, Runner}
      alias Orbital.MissionReference.{ConstellationScaling, ReferenceResolution.RefinedScreen}

      {config, _} = ConstellationScaling.fleet_day_inputs!("illumination", 1, 32)

      mission =
        ReferenceMission.prepare_anchors!(%{config | "sample_step_s" => 30, "max_step_s" => 30})

      [asset] = mission.assets
      scene = mission.context

      policy =
        Policy.new!(
          max_check_step_s: 2,
          time_tolerance_s: 0.1,
          max_iterations: 32,
          max_evaluations: 50000,
          entry_margin_s: 0,
          exit_margin_s: 0
        )

      build = fn deferred ->
        {sampler, lookup, _, _} =
          RefinedScreen.projectable!(
            [asset],
            30,
            scene,
            true,
            mission.requests,
            %{},
            30,
            deferred,
            1
          )

        base =
          WindowRefinement.new!(
            state_at: sampler,
            tracking_lookback_s: 1,
            time_tolerance_s: 0.1,
            max_extra_evaluations: 512
          )

        %{
          base
          | screening: RefinedScreen,
            screening_state: lookup,
            minimum_sample_count: 43201,
            summarize_empty_intervals: true,
            time_blocks: true,
            batch_scan: true
        }
      end

      native = build.(true)
      reference = build.(false)

      assert native.screening_state.(native.state_at, scene, asset, :discovery_context) ===
               reference.screening_state.(reference.state_at, scene, asset, :discovery_context)

      requests =
        for q <- mission.requests do
          {:ok, session, _} = Illumination.prepare(q, asset.capabilities[Illumination], scene)

          screen = fn r ->
            proofs =
              for {a, b} <- Screening.certified_interiors(r, asset, session, q),
                  x = max(a, q.starts_at_s - 2),
                  y = min(b, q.ends_at_s + 2),
                  x < y,
                  do: {x, y}

            {Screening.exclusion(r, asset, session, q),
             Screening.candidate_intervals(r, asset, session, q), proofs,
             RefinedScreen.indexed_samples(r, asset, q, scene, 2, 43201)}
          end

          assert screen.(native) === screen.(reference)
          {q, session}
        end

      select = Screening.projected_selector(native, [asset], mission.requests, scene)
      {selected, plans} = select.(asset, %{native | plan_pairs: true})
      assert selected == select.(asset, reference)
      assert map_size(plans) > 0
      planned = %{native | pair_plans: plans}

      for q <- selected do
        {session, assumptions, spans} = Map.fetch!(plans, q.id)

        assert {:ok, ^session, ^assumptions} =
                 Illumination.prepare(q, asset.capabilities[Illumination], scene)

        assert spans === Screening.candidate_intervals(reference, asset, session, q)

        assert RefinedScreen.indexed_samples(planned, asset, q, scene, 2, 43201) ==
                 RefinedScreen.indexed_samples(reference, asset, q, scene, 2, 43201)
      end

      candidates = mission.requests

      production = %{
        policy
        | time_tolerance_s: 0.01,
          entry_margin_s: 0.5,
          exit_margin_s: 0.5,
          max_iterations: 64
      }

      for controls <- [
            policy,
            production,
            %{production | entry_margin_s: 1.0e-10},
            %{production | exit_margin_s: 3600}
          ] do
        results = Screening.search_batch(planned, asset, candidates, scene, controls)
        assert map_size(results) == length(candidates)
        accelerated = %{native | batch_results: results}

        evidence =
          for {q, s} <- requests do
            assert is_function(results[q.id], 1)
            {:ok, windows, _, e} = Runner.run(asset, q, s, reference, controls, :summary)
            {:ok, ^windows, _, fast} = Runner.run(asset, q, s, accelerated, controls, :summary)
            for k <- ~w(status total_evaluation_count), do: assert(fast[k] === e[k])
            assert (fast["fine_scanned_s"] || 0) === (e["fine_scanned_s"] || 0)

            if e["block_sample_counts"],
              do: assert(fast["block_sample_counts"] === e["block_sample_counts"])

            assert retained(asset, q, scene, accelerated, controls) ===
                     retained(asset, q, scene, reference, controls)

            fast
          end

        assert Enum.sum(Enum.map(evidence, & &1["total_evaluation_count"])) > 0
        reasons = for e <- evidence, w <- e["windows"], do: w["reason"]

        cond do
          controls.entry_margin_s == 1.0e-10 ->
            assert "timing_margin_below_epoch_resolution" in reasons

          controls.exit_margin_s == 3600 ->
            assert "removed_by_mission_timing_margins" in reasons

          true ->
            assert "accepted" in reasons
        end
      end

      # Narrow the query to one invisible cell. A precomputed decoder must
      # never override the reference exclusion, even if already present.
      start = Orbital.Foundation.Epoch.to_seconds(hd(asset.trajectory.states).epoch)

      {excluded, session} =
        Enum.find_value(requests, fn {q, s} ->
          narrow = %{q | starts_at_s: start, ends_at_s: start + 30}
          if Screening.exclusion(native, asset, s, narrow), do: {narrow, s}
        end)

      blocked = %{
        native
        | batch_results: %{excluded.id => fn _ -> flunk("decoded an excluded request") end}
      }

      assert {:ok, [], [],
              %{"status" => "excluded_by_visibility_bound", "total_evaluation_count" => 0}} =
               Runner.run(asset, excluded, session, blocked, policy, :summary)

      assert retained(asset, excluded, scene, blocked, policy) ===
               retained(asset, excluded, scene, reference, policy)

      for {limit, reason} <- [
            {%{policy | max_evaluations: 1}, :evaluation_budget},
            {%{policy | max_iterations: 1}, :iteration_limit}
          ] do
        limited = Screening.search_batch(native, asset, candidates, scene, limit)
        assert {:fallback, reason} in Map.values(limited)

        for {q, s} <- requests, match?({:fallback, _}, limited[q.id]) do
          assert Runner.run(asset, q, s, %{native | batch_results: limited}, limit, :summary) ===
                   Runner.run(asset, q, s, reference, limit, :summary)
        end
      end

      [{q, s} | _] = requests
      source = native.screening_state.(native.state_at, scene, asset, :search_source)

      # Over 4096 complete observations but within one 100k evaluation
      # budget. The following small pair must also stay native.
      heavy = %{q | starts_at_s: start + 2, ends_at_s: start + 4112}
      light = %{heavy | id: "light", ends_at_s: start + 42}
      dense = %{native | screening: nil, tracking_lookback_s: 2, time_blocks: false}
      limit = %{production | max_evaluations: 100_000}

      inputs =
        for request <- [heavy, light],
            do: {request, s, [{request.starts_at_s, request.ends_at_s}], []}

      batch = Illumination.Search.run(source, inputs, dense, limit)

      for request <- [heavy, light] do
        assert is_function(batch[request.id], 1)
        {:ok, windows, _, expected} = Runner.run(asset, request, s, dense, limit, :summary)
        {:ok, ^windows, [], actual} = batch[request.id].(s)
        assert actual["total_evaluation_count"] === expected["total_evaluation_count"]
        if request == heavy, do: assert(actual["block_sample_counts"]["evaluated"] > 4096)
      end

      fallback = fn request, spans, controls ->
        Illumination.Search.run(source, [{request, s, spans, []}], native, controls)[request.id]
      end

      assert fallback.(%{q | starts_at_s: q.starts_at_s - 86401}, [], policy) ==
               {:fallback, :unsupported_source}

      assert fallback.(q, List.duplicate({q.starts_at_s, q.ends_at_s}, 4097), policy) ==
               {:fallback, :chunk_limit}

      assert fallback.(q, [{q.starts_at_s, q.ends_at_s}], %{
               policy
               | max_check_step_s: 0.00001,
                 time_tolerance_s: 0.000001
             }) == {:fallback, :epoch_resolution}
    end

    test "native certified interiors preserve window edges and scheduling with fewer evaluations" do
      alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}
      {mission, study} = ConstellationScaling.clustered_inputs!(6)

      opts = [
        include_samples: false,
        refined_screen: true,
        discovery_sink: :summary,
        coarse_scan_s: 30,
        anchor_step_s: 30,
        discovery_workers: 2,
        time_blocks: true,
        sparse_grid_budget: 100_000_000
      ]

      dense = Reference.run!(mission, study, Keyword.put(opts, :certified_interiors, false))
      fast = Reference.run!(mission, study, opts)

      edges = fn report ->
        Enum.map(
          report["opportunities"],
          &Map.take(&1, ~w(id asset_id request_id starts_at_s ends_at_s))
        )
      end

      assert edges.(fast) == edges.(dense)

      assert fast["sparse_discovery"]["fine_scanned_pair_s"] <
               dense["sparse_discovery"]["fine_scanned_pair_s"]

      assert Enum.map(fast["opportunities"], & &1["sample_count"]) !=
               Enum.map(dense["opportunities"], & &1["sample_count"])

      for key <- ~w(selection_decisions activities) do
        without_counts = fn report ->
          Enum.map(report[key], fn row ->
            elem(pop_in(row, ["opportunity_evidence", "sample_count"]), 1)
          end)
        end

        assert without_counts.(fast) == without_counts.(dense)
      end

      assert fast["remaining_resource_budgets"] == dense["remaining_resource_budgets"]

      assert fast["sparse_discovery"]["opportunity_evaluation_count"] <
               dense["sparse_discovery"]["opportunity_evaluation_count"]
    end

    @tag :integration
    test "node-local indexed batches preserve evidence across placement and explicit retry" do
      alias Orbital.MissionReference.NativeReplayFixture

      jobs = [0.003, -0.003]
      expected = Enum.map(jobs, &NativeReplayFixture.illumination/1)

      [first, second] =
        for _ <- 1..2 do
          {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
          on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
          :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])

          {:ok, _} =
            :peer.call(peer, Application, :ensure_all_started, [:orbital_mission_reference])

          :ok =
            :peer.call(peer, Illumination.Native, :load!, [
              System.fetch_env!("ORBITAL_TEST_ILLUMINATION_NIF"),
              [combine_workers: true]
            ])

          peer
        end

      run = fn peer, slope ->
        :peer.call(peer, NativeReplayFixture, :illumination, [slope], 60_000)
      end

      for placement <- [[first, second], [second, first]] do
        tasks =
          Enum.zip_with(placement, jobs, fn peer, slope ->
            Task.async(fn -> run.(peer, slope) end)
          end)

        assert Task.await_many(tasks, 65_000) === expected
      end

      :ok = :peer.stop(first)
      assert catch_exit(run.(first, hd(jobs)))
      assert run.(second, hd(jobs)) === hd(expected)
    end

    test "indexed wire bounds and fused callers preserve isolated table indices" do
      alias Illumination.{Batch, Indexed, Native.KernelV9}

      mission =
        ReferenceMission.load!("priv/studies/reference_illumination.json")
        |> ReferenceMission.prepare!()

      [asset] = mission.assets
      [request] = mission.requests

      {:ok, session, _} =
        Illumination.prepare(request, asset.capabilities[Illumination], mission.context)

      [s, p | _] = asset.trajectory.states
      {:ok, a} = Indexed.pack_state(s, session.scene)
      {:ok, b} = Indexed.pack_state(p, session.scene)
      site = Indexed.pack_site(session)
      work = <<1::32, 0::32, 0::32>>

      assert KernelV9.evaluate_one(a <> b, site, work) ===
               KernelV9.evaluate_indexed(a <> b, site, work)

      first = {self(), a <> b, site, work, 1}
      second_site = Indexed.pack_site(%{session | min_elevation: 12.0})
      second = {self(), b, second_site, <<0::32, 0::32, 0xFFFFFFFF::32>>, 1}

      assert Batch.fused([first, second]) ===
               KernelV9.evaluate_one(a <> b, site, work) <>
                 KernelV9.evaluate_one(b, second_site, elem(second, 3))

      assert {:error, :invalid_native_geometry} ==
               Batch.fused([put_elem(first, 3, <<2::32, 0::32, 0::32>>), second])

      for {states, sites, items} <- [
            {a <> <<0>>, site, work},
            {a, site <> <<0>>, work},
            {a, site, work <> <<0>>},
            {a, site, work},
            {a, site, :binary.copy(<<0::32, 0::32, 0xFFFFFFFF::32>>, 4097)}
          ] do
        assert_raise ArgumentError, fn -> KernelV9.evaluate_indexed(states, sites, items) end
      end
    end
  end

  test "indexed batches preserve positions, row-local errors, masks, and selected evidence" do
    p =
      ReferenceMission.load!("priv/studies/reference_illumination.json")
      |> ReferenceMission.prepare!()

    [asset] = p.assets
    [request] = p.requests
    {:ok, session, _} = Illumination.prepare(request, asset.capabilities[Illumination], p.context)
    [first, second | _] = asset.trajectory.states
    bad = %{first | position_km: {0, 0, 0}}
    descriptor = Illumination.batch_descriptor(session)
    work = [{0, 0, nil}, {2, 0, nil}, {1, 0, 0}, {1, 0, 2}, {0, 0, nil}]
    states = [first, second, bad]
    rows = Illumination.evaluate_indexed(descriptor, states, [session], work, [0, 2, 4])
    assert Enum.map(rows, & &1.index) == Enum.to_list(0..4)

    assert Enum.map(rows, & &1.status) == [
             :ok,
             :spacecraft_inside_reference_body,
             :ok,
             :spacecraft_inside_reference_body,
             :ok
           ]

    [a, b, c, d, e] = rows
    assert Map.delete(a, :index) === Map.delete(e, :index)
    assert b.known == 0 and d.passed == 0
    assert Bitwise.band(a.known, 192) == 0
    assert Bitwise.band(c.known, 192) == 192
    assert [a.evidence] === elem(Illumination.evaluate_batch([{first, nil}], session), 1)
    assert byte_size(c.margins) == length(Illumination.margin_columns()) * 8

    assert_raise ArgumentError, fn ->
      Illumination.evaluate_indexed(
        %{descriptor | time_system: :invalid},
        states,
        [session],
        work
      )
    end

    for invalid <- [
          [{3, 0, nil}],
          [{-1, 0, nil}],
          [{0, 1, nil}],
          [{0, 0, 3}],
          List.duplicate({0, 0, nil}, 4097)
        ] do
      assert_raise ArgumentError, fn ->
        Illumination.evaluate_indexed(descriptor, states, [session], invalid)
      end
    end
  end

  if System.get_env("ORBITAL_TEST_ILLUMINATION_NIF") do
    test "native and reference classifications agree over trajectory, priors and adjacent limits" do
      prepared =
        ReferenceMission.load!("priv/studies/reference_illumination.json")
        |> ReferenceMission.prepare!()

      [asset] = prepared.assets
      [request] = prepared.requests

      {:ok, session, _} =
        Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

      states = asset.trajectory.states

      for slope <- [0.003, -0.003] do
        biased = %{session | target_radius: 3.0, bias_slope: slope}

        for batch <- Enum.chunk_every(states, 32) do
          {:ok, native} = Illumination.contributions(batch, biased)
          {:ok, reference} = Illumination.contributions(batch, %{biased | backend: :elixir})

          for {{v, inputs}, {w, expected}} <- Enum.zip(native, reference) do
            assert_in_delta v, w, 1.0e-12

            for {x, y} <- Enum.zip(inputs, expected),
                do: assert_in_delta(x, y, 1.0e-10 * max(1, abs(y)))
          end
        end
      end

      descriptor = Illumination.batch_descriptor(session)

      work =
        Enum.flat_map(0..(length(states) - 1), fn
          0 -> [{0, 0, nil}]
          i -> [{i, 0, nil}, {i, 0, i - 1}]
        end)

      indices = Enum.to_list(0..(length(work) - 1))
      native = Illumination.evaluate_indexed(descriptor, states, [session], work, indices)

      reference =
        Illumination.evaluate_indexed(
          descriptor,
          states,
          [%{session | backend: :elixir}],
          work,
          indices
        )

      for {a, b} <- Enum.zip(native, reference), do: assert_parity(a, b)
      # Full diagnostics project signed guard margins from the selected backend.
      first = hd(states)

      source =
        Orbital.Events.EventSearch.Source.new!(
          fn _ -> {:ok, first} end,
          first.epoch,
          List.last(states).epoch,
          first.frame,
          %{}
        )

      {:ok, functions} = Illumination.opportunity_functions(session, source, 1)

      for {id, column} <- [{"spacecraft_sunlit", 3}, {"specular_geometry", 4}] do
        f = Enum.find(functions, &(&1.id == id))
        assert {:ok, value, nil, _} = Orbital.Events.EventSearch.Function.call(f, first)
        assert value === Enum.at(unpack(hd(native).margins), column)
      end

      c = Enum.at(native, 2)
      # A parameter threshold and each adjacent representable value exercise both comparisons.
      measured = c.evidence.metrics

      limits = [
        {:min_elevation, measured["elevation_deg"]},
        {:max_incidence, measured["mirror_incidence_deg"]},
        {:max_sun_elevation, measured["target_sun_elevation_deg"]},
        {:max_rate, measured["required_tracking_rate_deg_s"]},
        {:dimension, 0.05 * 1000 * measured["nominal_footprint_minor_km"]}
      ]

      for {field, value} <- limits, value != nil, threshold <- adjacent(value) do
        configured = Map.put(session, field, threshold)
        [actual] = Illumination.evaluate_indexed(descriptor, states, [configured], [{1, 0, 0}])

        [expected] =
          Illumination.evaluate_indexed(descriptor, states, [%{configured | backend: :elixir}], [
            {1, 0, 0}
          ])

        assert actual.backend == :rust and expected.backend == :elixir

        assert {actual.status, actual.known, actual.passed} ===
                 {expected.status, expected.known, expected.passed}

        for {{left, right}, {_, _, tol}} <-
              Enum.zip(
                Enum.zip(unpack(actual.margins), unpack(expected.margins)),
                Illumination.margin_columns()
              ) do
          assert abs(left - right) <= tol
        end
      end
    end

    defp assert_parity(a, b) do
      assert a.backend == :rust and b.backend == :elixir
      assert {a.index, a.status, a.known, a.passed} === {b.index, b.status, b.known, b.passed}

      for {{x, y}, {_, _, tol}} <-
            Enum.zip(
              Enum.zip(unpack(a.margins), unpack(b.margins)),
              Illumination.margin_columns()
            ) do
        assert abs(x - y) <= tol
      end

      for {k, v} <- a.evidence.metrics do
        ref = Map.fetch!(b.evidence.metrics, k)

        cond do
          is_number(v) -> assert abs(v - ref) <= 1.0e-9
          is_list(v) -> assert Enum.zip_with(v, ref, &(abs(&1 - &2) <= 1.0e-12)) |> Enum.all?()
          true -> assert v === ref
        end
      end
    end

    defp unpack(binary), do: for(<<v::float-64 <- binary>>, do: v)
    defp adjacent(value) when value == 0, do: [0.0, 5.0e-324, -5.0e-324]

    defp adjacent(value) do
      <<bits::64>> = <<value::float-64>>

      for b <- [bits - 1, bits, bits + 1] do
        <<v::float-64>> = <<b::64>>
        v
      end
    end
  end

  test "summary search preserves windows, failure evidence and every observation count" do
    alias Orbital.MissionAnalysis.Opportunity.{Policy, Runner}
    alias Orbital.MissionReference.{ConstellationScaling, ReferenceResolution}

    {mission, study} = ConstellationScaling.fleet_inputs!("illumination", 6, 25)

    {:ok, prepared} =
      ReferenceResolution.prepare(
        mission,
        study["resolution_level"],
        [tracking_lookback_s: 1, time_tolerance_s: 0.01, max_extra_evaluations: 512],
        true
      )

    policy =
      Policy.new!(
        max_check_step_s: 2,
        time_tolerance_s: 0.1,
        max_iterations: 32,
        max_evaluations: 50000,
        entry_margin_s: 0,
        exit_margin_s: 0
      )

    asset = hd(prepared.assets)
    refinement = prepared.options[:window_refinement]

    comparisons =
      for request <- prepared.requests do
        {:ok, session, _} =
          Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

        {:ok, windows, all, evidence} =
          Runner.run(asset, request, session, refinement, policy, false)

        {:ok, ^windows, summary, ^evidence} =
          Runner.run(asset, request, session, refinement, policy, :summary)

        project = fn rows ->
          for row <- rows,
              do:
                {row["epoch_s"], row["feasible"],
                 for(check <- row["checks"], not check["passed"], do: check["id"])}
        end

        assert project.(all) === project.(summary)
        length(summary)
      end

    assert Enum.sum(comparisons) > 0
  end

  test "ordered batch margins match scalar evidence across shadow, missing lookback and an exact threshold" do
    prepared =
      ReferenceMission.load!("priv/studies/reference_illumination.json")
      |> ReferenceMission.prepare!()

    [request] = prepared.requests
    [asset] = prepared.assets

    {:ok, session, _} =
      Illumination.prepare(request, asset.capabilities[Illumination], prepared.context)

    states = asset.trajectory.states
    pairs = Enum.zip(states, [nil | states])
    {:ok, first} = Illumination.evaluate(hd(states), nil, session)
    elevation = first.metrics["elevation_deg"]
    by_epoch = Map.new(states, &{Orbital.Foundation.Epoch.to_seconds(&1.epoch), &1})

    source =
      Orbital.Events.EventSearch.Source.new!(
        fn t -> {:ok, Map.fetch!(by_epoch, t)} end,
        hd(states).epoch,
        List.last(states).epoch,
        hd(states).frame,
        %{}
      )

    lookback =
      Orbital.Foundation.Epoch.to_seconds(Enum.at(states, 1).epoch) -
        Orbital.Foundation.Epoch.to_seconds(hd(states).epoch)

    for threshold <- [elevation - 1.0e-10, elevation, elevation + 1.0e-10] do
      session = %{session | min_elevation: threshold}

      {:ok, evaluation, functions, lookup, decode, failures} =
        Illumination.compact_opportunity(session, source, lookback, true)

      for chunk <- Enum.chunk_every(pairs, 32) do
        {:ok, batch} = Illumination.evaluate_batch(chunk, session)
        assert length(batch) == length(chunk)
        {:ok, projected} = evaluation.scan_batch.(Enum.map(chunk, &elem(&1, 0)))

        for {row, {:ok, 1, nil, metadata}} <- Enum.zip(batch, projected) do
          metadata = Orbital.Artifact.JsonSafety.normalize_input!(metadata, "event metadata")
          expected = Evaluation.new!(row.checks, row.metrics)

          assert decode.(metadata) === %{
                   "checks" => expected.checks,
                   "metrics" => expected.metrics,
                   "feasible" => Evaluation.feasible?(expected)
                 }

          assert failures.(metadata) == for(c <- expected.checks, not c["passed"], do: c["id"])
          assert Enum.map(functions, &lookup.(metadata, &1.id)) === expected.checks
        end

        for {{state, prior}, row} <- Enum.zip(chunk, batch) do
          assert {:ok, Evaluation.new!(row.checks, row.metrics)} ===
                   Illumination.evaluate(state, prior, session)
        end
      end

      {:ok, [boundary]} = Illumination.evaluate_batch([hd(pairs)], session)
      check = Enum.find(boundary.checks, &(&1["id"] == "minimum_elevation_deg"))
      assert check["passed"] == elevation >= threshold
    end

    bad = %{hd(states) | position_km: {0, 0, 0}}

    assert {:error, :spacecraft_inside_reference_body} ==
             Illumination.evaluate_batch([{bad, nil}], session)
  end
end
