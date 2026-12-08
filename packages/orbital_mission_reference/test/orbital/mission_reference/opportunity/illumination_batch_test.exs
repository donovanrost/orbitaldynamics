defmodule Orbital.MissionReference.Opportunity.IlluminationBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionReference.ReferenceMission
  alias Orbital.MissionAnalysis.Evaluation
  alias Orbital.Reflector.Models.Illumination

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

      {:ok, evaluation, functions, lookup, decode} =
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
