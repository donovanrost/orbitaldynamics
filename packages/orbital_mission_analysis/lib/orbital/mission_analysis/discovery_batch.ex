defmodule Orbital.MissionAnalysis.DiscoveryBatch do
  @moduledoc false

  # Process messages copy heap terms. Transmit repeated evidence once per
  # batch so the coordinator can retain shared references when it rejoins rows.
  @evidence ~w(model trajectory_assumptions assumptions sampled_pair_screen)

  def run(chunks, workers, nodes, evaluate, scene \\ nil) do
    # A window bounds completed results waiting behind a slower earlier chunk.
    chunks
    |> Stream.zip(Stream.cycle(nodes))
    |> Stream.chunk_every(workers)
    |> Stream.flat_map(fn window ->
      Task.async_stream(
        window,
        fn {chunk, worker_node} ->
          on_node(worker_node, fn ->
            try do
              evaluate.(chunk) |> pack(scene)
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
    |> Enum.reduce_while({:ok, [], %{}, %{}}, fn
      {:ok, {:ok, refs, table, sessions}}, {:ok, chunks, shared, retained} ->
        {table, shared} = share_evidence(table, shared)

        retained =
          Enum.reduce(sessions, retained, fn {id, value}, acc ->
            Map.put(acc, id, restore_session(value, scene))
          end)

        {:cont, {:ok, [unpack(refs, table) | chunks], shared, retained}}

      {:ok, {:error, _} = error}, _ ->
        {:halt, error}

      {:ok, {:raised, exception, stack}}, _ ->
        reraise exception, stack

      {:exit, reason}, _ ->
        {:halt, {:error, {:discovery_worker_exit, reason}}}
    end)
    |> case do
      {:ok, chunks, _shared, sessions} ->
        {:ok, chunks |> Enum.reverse() |> Enum.concat(), sessions}

      error ->
        error
    end
  end

  def on_node(worker, work) when worker == node(), do: work.()

  def on_node(worker, work) do
    :erpc.call(worker, work)
  catch
    :error, {:erpc, reason} -> {:error, {:discovery_node_failure, worker, reason}}
  end

  defp pack({:error, _} = error, _), do: error

  defp pack({:ok, rows, sessions}, scene) do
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

    # The campaign dataset is shared by all surface-model sessions. Reattach
    # the coordinator's identical scene after crossing the process boundary.
    {:ok, references, Map.new(index, fn {evidence, id} -> {id, evidence} end),
     pack_sessions(sessions, scene)}
  end

  @doc false
  def pack_sessions(sessions, scene) do
    Map.new(sessions, fn {id, value} -> {id, pack_session(value, scene)} end)
  end

  @doc false
  def pack_session(%{scene: scene} = value, scene), do: {:scene, Map.delete(value, :scene)}
  def pack_session(value, _), do: {:value, value}

  @doc false
  def restore_session({:scene, fields}, scene), do: Map.put(fields, :scene, scene)
  def restore_session({:value, value}, _scene), do: value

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
