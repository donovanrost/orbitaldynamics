defmodule Orbital.MissionReference.TrajectoryBlocks.Preparation do
  alias Orbital.Astro.Trajectory.Rows
  @moduledoc false
  alias Orbital.Astro.Propagators.J2.Batch

  # All zonal members share an unforced Earth/UTC mesh.
  def new(directory, backend, body, duration, cadence, step) do
    unless backend in [:native, :reference], do: raise(ArgumentError, "invalid prepare_backend")

    if directory != nil and backend == :native and cadence == trunc(cadence) and
         step == trunc(step) and Batch.available?() do
      %{
        body: body,
        duration: duration,
        cadence: cadence,
        step: step,
        capacity: Batch.capacity(duration, cadence),
        bytes: Rows.count(duration, cadence) * Rows.row_bytes()
      }
    end
  end

  defp compute(mesh, seeds) do
    case Batch.run(seeds, mesh.body, mesh.duration, mesh.cadence, mesh.step) do
      {:ok, rows} ->
        bytes = mesh.bytes
        for <<member::binary-size(^bytes) <- rows>>, do: :binary.copy(member)

      {:error, _} ->
        # Re-run each member in the scalar path at its turn. A bad later
        # seed must never suppress valid earlier results.
        List.duplicate(nil, div(byte_size(seeds), Rows.row_bytes()))
    end
  end

  defp seeds(jobs),
    do: for(job <- jobs, into: <<>>, do: Rows.pack(job.scenario.initial_state, 0.0))

  def eager(jobs, mesh, workers, finish) do
    width = if mesh, do: mesh.capacity, else: 1

    chunks =
      jobs
      |> Enum.chunk_by(&(&1.provider == :j2))
      |> Enum.flat_map(fn [job | _] = group ->
        Enum.chunk_every(group, if(job.provider == :j2, do: width, else: 1))
      end)

    run = fn chunk ->
      rows = if mesh && hd(chunk).provider == :j2, do: compute(mesh, seeds(chunk)), else: [nil]
      Enum.zip_with(chunk, rows, finish)
    end

    if workers == 1 do
      Enum.flat_map(chunks, run)
    else
      chunks
      |> Task.async_stream(
        fn chunk ->
          try do
            {:ok, run.(chunk)}
          rescue
            e -> {:error, e, __STACKTRACE__}
          end
        end,
        max_concurrency: workers,
        ordered: true,
        timeout: :infinity
      )
      |> Enum.flat_map(fn
        {:ok, {:ok, rows}} -> rows
        {:ok, {:error, e, stack}} -> reraise e, stack
        {:exit, reason} -> exit(reason)
      end)
    end
  end

  # Only the run owner may publish or spend spool bytes. The supervised
  # producer holds one chunk and waits for each slot before moving on.
  def start(_, _, nil), do: nil

  def start(supervisor, jobs, mesh) do
    start_zonal(supervisor, Enum.filter(jobs, &(&1.provider == :j2)), mesh)
  end

  defp start_zonal(_, [], _), do: nil

  defp start_zonal(supervisor, [first | rest], mesh) do
    chunks = [[first] | Enum.chunk_every(rest, min(4, mesh.capacity))]
    inputs = Enum.map(chunks, fn jobs -> {Enum.map(jobs, & &1.id), seeds(jobs)} end)

    {:ok, pid} =
      Task.Supervisor.start_child(
        supervisor,
        fn ->
          Enum.each(inputs, fn {ids, packed} ->
            Enum.each(Enum.zip(ids, compute(mesh, packed)), fn {id, rows} ->
              receive do
                {:take, caller, ref, ^id} -> send(caller, {ref, rows})
                {:take, _, _, _} -> exit(:normal)
              end
            end)
          end)
        end,
        shutdown: :brutal_kill
      )

    pid
  end

  def take(nil, _), do: nil

  def take(pid, id) do
    ref = Process.monitor(pid)
    send(pid, {:take, self(), ref, id})

    receive do
      {^ref, rows} ->
        Process.demonitor(ref, [:flush])
        rows

      {:DOWN, ^ref, :process, ^pid, _} ->
        nil
    end
  end
end
