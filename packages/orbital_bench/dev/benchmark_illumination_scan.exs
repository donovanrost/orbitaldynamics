# From packages/orbital_mission_reference, run with MIX_ENV=prod mix run.
alias Orbital.MissionReference.ReferenceMission
alias Orbital.Reflector.Models.Illumination
alias Orbital.MissionAnalysis.Evaluation

p =
  ReferenceMission.load!("priv/studies/reference_illumination.json")
  |> ReferenceMission.prepare!()

[asset] = p.assets
[request] = p.requests
{:ok, session, _} = Illumination.prepare(request, asset.capabilities[Illumination], p.context)
states = asset.trajectory.states
chunks = Enum.zip(states, [nil | states]) |> Enum.chunk_every(32)

# Include packing and evidence validation at the same boundary used by the event adapter.
validate = fn row -> Evaluation.new!(row.checks, row.metrics) end

scalar = fn ->
  for chunk <- chunks, {state, prior} <- chunk do
    {:ok, row} = Illumination.evaluate(state, prior, session)
    validate.(row)
  end
end

batch = fn ->
  Enum.flat_map(chunks, fn chunk ->
    {:ok, rows} = Illumination.evaluate_batch(chunk, session)
    Enum.map(rows, validate)
  end)
end

unless scalar.() === batch.(), do: raise("illumination evidence mismatch")

runs =
  for round <- 1..9, reduce: %{scalar: [], batch: []} do
    times ->
      modes = [scalar: scalar, batch: batch]

      Enum.reduce(if(rem(round, 2) == 1, do: modes, else: Enum.reverse(modes)), times, fn {mode,
                                                                                           run},
                                                                                          acc ->
        :erlang.garbage_collect()
        {us, _} = :timer.tc(run)
        Map.update!(acc, mode, &[us | &1])
      end)
  end

IO.puts(:json.encode(%{states: length(states), batch_rows: 32, samples_us: runs}))
