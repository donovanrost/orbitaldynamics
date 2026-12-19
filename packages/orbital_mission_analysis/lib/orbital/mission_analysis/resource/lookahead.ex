defmodule Orbital.MissionAnalysis.Resource.Lookahead do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget

  # Stop launching at either watermark. At most one more result per running
  # worker can arrive. Dispatch in order so the head is always reachable.
  @buffer_bytes 16 * 1024 * 1024
  @buffer_count 128

  def stream(rows, workers, project, timeout \\ :infinity) do
    jobs = Enum.reject(rows, fn {kind, _} -> kind in [:inline, :zero] end)

    Stream.resource(
      fn ->
        {:ok, supervisor} = Task.Supervisor.start_link()

        %{
          supervisor: supervisor,
          rows: rows,
          jobs: jobs,
          running: %{},
          ready: %{},
          bytes: 0,
          workers: workers,
          timeout: timeout
        }
      end,
      fn
        %{rows: []} = pool ->
          {:halt, pool}

        %{rows: [{kind, {id, _, _} = row} | rest]} = pool ->
          pool = fill(pool, project, if(kind == :inline, do: workers - 1, else: workers))
          {result, pool} = take(pool, kind, id, project)
          # Inline work and failed workers both return nil. A prior refill
          # may still occupy every slot when the inline row reaches the head.
          pool =
            if is_nil(result) and map_size(pool.running) == workers, do: collect(pool), else: pool

          {[{row, result}], %{pool | rows: rest}}
      end,
      fn pool ->
        for {_, {task, _, _, _}} <- pool.running, do: Task.shutdown(task, :brutal_kill)
        Supervisor.stop(pool.supervisor)

        for {_, {_, _, _, us, _}} <- pool.ready,
            do: Budget.count_stage("resource_discarded_us", us)
      end
    )
  end

  defp fill(%{jobs: []} = pool, _, _), do: pool

  defp fill(pool, _, slots)
       when map_size(pool.running) >= slots or
              map_size(pool.ready) >= @buffer_count or pool.bytes >= @buffer_bytes,
       do: pool

  defp fill(%{jobs: [{kind, {id, _, _} = row} | rest]} = pool, project, slots) do
    job = Budget.time_stage("resource_projection", fn -> project.(kind, row) end)

    task =
      Task.Supervisor.async_nolink(pool.supervisor, fn ->
        start = System.monotonic_time(:microsecond)
        {result, stages} = Budget.with_stage_times(job)
        stop = System.monotonic_time(:microsecond)
        {result, stages, start, stop - start, :erlang.external_size(result)}
      end)

    deadline =
      if pool.timeout != :infinity, do: System.monotonic_time(:millisecond) + pool.timeout

    running = Map.put(pool.running, task.ref, {task, id, kind, deadline})
    Budget.peak_stage("resource_peak_tasks", map_size(running))
    fill(%{pool | jobs: rest, running: running}, project, slots)
  end

  defp take(pool, :zero, _, _), do: {:zero, pool}
  defp take(pool, :inline, _, _), do: {nil, pool}

  defp take(pool, kind, id, project) do
    case Map.pop(pool.ready, id) do
      {nil, _} ->
        pool |> collect() |> fill(project, pool.workers) |> take(kind, id, project)

      {{result, stages, start, us, bytes}, ready} ->
        prefix = if kind == :booked, do: "booked_", else: "worker_"
        for {name, value} <- stages, do: Budget.count_stage(prefix <> name, value)
        if is_nil(result), do: Budget.count_stage("#{kind}_serial_fallbacks")
        if start, do: record(id, kind, start, us)
        {result, %{pool | ready: ready, bytes: pool.bytes - bytes}}
    end
  end

  # A scalar trace point for the fleet benchmark, independent of report data.
  defp record(_id, kind, _start, us), do: Budget.count_stage("#{kind}_worker_us", us)

  defp collect(%{running: running} = pool) do
    {ref, task, wait} =
      if pool.timeout == :infinity do
        {nil, nil, :infinity}
      else
        {ref, {task, _, _, deadline}} = Enum.min_by(running, fn {_, entry} -> elem(entry, 3) end)
        {ref, task, max(0, deadline - System.monotonic_time(:millisecond))}
      end

    receive do
      {key, reply} when is_map_key(running, key) ->
        Process.demonitor(key, [:flush])
        complete(pool, key, {:ok, reply})

      {:DOWN, key, :process, _, reason} when is_map_key(running, key) ->
        complete(pool, key, {:exit, reason})
    after
      wait ->
        Budget.count_stage("resource_worker_timeouts")
        complete(pool, ref, shutdown(task))
    end
  end

  @doc false
  def shutdown(task), do: Task.shutdown(task, :brutal_kill)

  defp complete(pool, ref, outcome) do
    {{_, id, kind, _}, running} = Map.pop!(pool.running, ref)

    reply =
      case outcome do
        {:ok, reply} ->
          reply

        _ ->
          Budget.count_stage("#{kind}_worker_losses")
          {nil, %{}, nil, 0, 0}
      end

    ready = Map.put(pool.ready, id, reply)
    bytes = pool.bytes + elem(reply, 4)
    Budget.peak_stage("resource_peak_buffer_bytes", bytes)
    Budget.peak_stage("resource_peak_buffer_count", map_size(ready))
    %{pool | ready: ready, running: running, bytes: bytes}
  end
end
