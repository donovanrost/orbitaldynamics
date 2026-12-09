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
