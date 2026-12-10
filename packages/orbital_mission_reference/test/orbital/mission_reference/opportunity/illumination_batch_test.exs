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
    test "native certified interiors preserve window edges and scheduling with fewer evaluations" do
      alias Orbital.MissionReference.{Attitude.Reference, ConstellationScaling}
      {mission, study} = ConstellationScaling.distinct_inputs!(6, 25)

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

      dense = Reference.run!(mission, study, opts)
      fast = Reference.run!(mission, study, Keyword.put(opts, :certified_interiors, true))

      edges = fn report ->
        Enum.map(
          report["opportunities"],
          &Map.take(&1, ~w(id asset_id request_id starts_at_s ends_at_s))
        )
      end

      assert edges.(fast) == edges.(dense)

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

    test "indexed wire bounds and fused callers preserve isolated table indices" do
      alias Illumination.{Batch, Indexed, Native.KernelV4}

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

      assert KernelV4.evaluate_one(a <> b, site, work) ===
               KernelV4.evaluate_indexed(a <> b, site, work)

      first = {self(), a <> b, site, work, 1}
      second_site = Indexed.pack_site(%{session | min_elevation: 12.0})
      second = {self(), b, second_site, <<0::32, 0::32, 0xFFFFFFFF::32>>, 1}

      assert Batch.fused([first, second]) ===
               KernelV4.evaluate_one(a <> b, site, work) <>
                 KernelV4.evaluate_one(b, second_site, elem(second, 3))

      assert {:error, :invalid_native_geometry} ==
               Batch.fused([put_elem(first, 3, <<2::32, 0::32, 0::32>>), second])

      for {states, sites, items} <- [
            {a <> <<0>>, site, work},
            {a, site <> <<0>>, work},
            {a, site, work <> <<0>>},
            {a, site, work},
            {a, site, :binary.copy(<<0::32, 0::32, 0xFFFFFFFF::32>>, 4097)}
          ] do
        assert_raise ArgumentError, fn -> KernelV4.evaluate_indexed(states, sites, items) end
      end
    end

    test "packed mixed spacecraft and site rows match independent broadcast calls" do
      pack = fn xs -> for x <- xs, into: <<>>, do: <<x::float-64>> end
      a = pack.([6900, 0, 0, 1, 0, 0])
      b = pack.([0, 7100, 0, 0, 1, 0])

      site = fn lon ->
        pack.([
          :math.cos(lon),
          :math.sin(lon),
          0,
          6378 * :math.cos(lon),
          6378 * :math.sin(lon),
          0,
          6378,
          0.005,
          1361,
          5,
          0.8,
          0.9,
          3,
          0.25,
          2
        ])
      end

      x = site.(0)
      y = site.(1.2)
      expected = Illumination.Native.evaluate(a, x) <> Illumination.Native.evaluate(b, y)
      assert expected == Illumination.Native.evaluate(a <> b, x <> y)
      assert byte_size(expected) == 2 * 20 * 8
      assert_raise ArgumentError, fn -> Illumination.Native.evaluate(a, y <> x) end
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

    # A parameter threshold and each adjacent representable value exercise both comparisons.
    measured = c.evidence.metrics

    limits = [
      {:min_elevation, measured["elevation_deg"]},
      {:max_incidence, measured["mirror_incidence_deg"]},
      {:max_sun_elevation, measured["target_sun_elevation_deg"]},
      {:max_rate, measured["required_tracking_rate_deg_s"]},
      {:min_irradiance, measured["nominal_irradiance_w_m2"]},
      {:dimension, 0.05 * 1000 * measured["nominal_footprint_minor_km"]},
      {:target_radius, measured["nominal_footprint_minor_km"] / 2}
    ]

    for {field, value} <- limits, value != nil, threshold <- adjacent(value) do
      configured = Map.put(session, field, threshold)
      [actual] = Illumination.evaluate_indexed(descriptor, states, [configured], [{1, 0, 0}])

      [expected] =
        Illumination.evaluate_indexed(descriptor, states, [%{configured | backend: :elixir}], [
          {1, 0, 0}
        ])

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

  defp unpack(binary), do: for(<<v::float-64 <- binary>>, do: v)
  defp adjacent(value) when value == 0, do: [0.0, 5.0e-324, -5.0e-324]

  defp adjacent(value) do
    <<bits::64>> = <<value::float-64>>

    for b <- [bits - 1, bits, bits + 1] do
      <<v::float-64>> = <<b::64>>
      v
    end
  end

  test "summary search preserves windows, failure evidence and every observation count" do
    alias Orbital.MissionAnalysis.Opportunity.{Policy, Runner}
    alias Orbital.MissionReference.{ConstellationScaling, ReferenceResolution}

    {mission, study} = ConstellationScaling.distinct_inputs!(6, 25)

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
    by_epoch = Map.new(states, &{&1.epoch.seconds_since_j2000, &1})

    source =
      Orbital.Events.EventSearch.Source.new!(
        fn t -> {:ok, Map.fetch!(by_epoch, t)} end,
        hd(states).epoch,
        List.last(states).epoch,
        hd(states).frame,
        %{}
      )

    lookback = Enum.at(states, 1).epoch.seconds_since_j2000 - hd(states).epoch.seconds_since_j2000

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
