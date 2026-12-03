defmodule OrbitalDynamics.MissionAnalysis.DiscoveryBatch do
  @moduledoc false

  # Process messages copy heap terms. Transmit repeated evidence once per
  # batch so the coordinator can retain shared references when it rejoins rows.
  @evidence ~w(model trajectory_assumptions assumptions sampled_pair_screen)

  def run(assets, workers, nodes, evaluate) do
    # A window bounds completed results waiting behind a slower earlier chunk.
    assets
    |> Stream.chunk_every(16)
    |> Stream.zip(Stream.cycle(nodes))
    |> Stream.chunk_every(workers)
    |> Stream.flat_map(fn window ->
      Task.async_stream(
        window,
        fn {chunk, worker_node} ->
          on_node(worker_node, fn ->
            try do
              evaluate.(chunk) |> pack()
            rescue
              exception -> {:raised, exception, __STACKTRACE__}
            end
          end)
        end,
        max_concurrency: workers,
        ordered: true,
        timeout: :infinity
      )
    end)
    |> Enum.reduce_while({:ok, [], %{}}, fn
      {:ok, {:ok, refs, table}}, {:ok, chunks, shared} ->
        {table, shared} = share_evidence(table, shared)
        {:cont, {:ok, [unpack(refs, table) | chunks], shared}}

      {:ok, {:error, _} = error}, _ ->
        {:halt, error}

      {:ok, {:raised, exception, stack}}, _ ->
        reraise exception, stack

      {:exit, reason}, _ ->
        {:halt, {:error, {:discovery_worker_exit, reason}}}
    end)
    |> case do
      {:ok, chunks, _shared} -> {:ok, chunks |> Enum.reverse() |> Enum.concat(), %{}}
      error -> error
    end
  end

  defp on_node(worker, work) when worker == node(), do: work.()

  defp on_node(worker, work) do
    :erpc.call(worker, work)
  catch
    :error, {:erpc, reason} -> {:error, {:discovery_node_failure, worker, reason}}
  end

  defp pack({:error, _} = error), do: error

  defp pack({:ok, rows, _sessions}) do
    {references, index} =
      Enum.map_reduce(rows, %{}, fn row, index ->
        {evidence, values} = Map.split(row, @evidence)

        case Map.fetch(index, evidence) do
          {:ok, id} ->
            {{id, values}, index}

          :error ->
            id = map_size(index)
            {{id, values}, Map.put(index, evidence, id)}
        end
      end)

    {:ok, references, Map.new(index, fn {evidence, id} -> {id, evidence} end)}
  end

  # The same provenance often arrives from hundreds of workers. Reuse exact
  # terms on the receiving heap; cap the lookup table for heterogeneous fleets.
  defp share_evidence(table, shared) do
    Enum.reduce(table, {table, shared}, fn {id, evidence}, {rows, seen} ->
      case Map.fetch(seen, evidence) do
        {:ok, original} -> {Map.put(rows, id, original), seen}
        :error when map_size(seen) < 512 -> {rows, Map.put(seen, evidence, evidence)}
        :error -> {rows, seen}
      end
    end)
  end

  defp unpack(references, table) do
    Enum.map(references, fn {id, values} -> Map.merge(Map.fetch!(table, id), values) end)
  end
end
