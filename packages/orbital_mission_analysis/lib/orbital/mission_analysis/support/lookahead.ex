defmodule Orbital.MissionAnalysis.Support.Lookahead do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget

  # Stop launching at either watermark. At most one more result per running
  # worker can arrive. Dispatch in order so the head is always reachable.
  @buffer_bytes 16 * 1024 * 1024
  @buffer_count 128

  def stream(rows, workers, project, opts \\ []) do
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
          stage: Keyword.get(opts, :stage, :resource),
          timeout: Keyword.get(opts, :timeout, :infinity)
        }
      end,
      fn
        %{rows: []} = pool ->
          {:halt, pool}

        %{rows: [{kind, {id, _, _} = row} | rest]} = pool ->
          pool = fill(pool, project, if(kind == :inline, do: workers - 1, else: workers))
          {result, inline?, pool} = take(pool, kind, id, project)
          # A prior refill may still occupy every slot at an inline head.
          pool =
            if inline? and map_size(pool.running) == workers, do: collect(pool), else: pool

          {[{row, result}], %{pool | rows: rest}}
      end,
      fn pool ->
        for {_, {task, _, _, _}} <- pool.running, do: Task.shutdown(task, :brutal_kill)
        Supervisor.stop(pool.supervisor)

        for {_, {_, _, _, us, _}} <- pool.ready,
            do: Budget.count_stage("#{pool.stage}_discarded_us", us)
      end
    )
  end

  defp fill(%{jobs: []} = pool, _, _), do: pool

  defp fill(pool, _, slots)
       when map_size(pool.running) >= slots or
              map_size(pool.ready) >= @buffer_count or pool.bytes >= @buffer_bytes,
       do: pool

  defp fill(%{jobs: [{kind, {id, _, _} = row} | rest]} = pool, project, slots) do
    job = Budget.time_stage("#{pool.stage}_projection", fn -> project.(kind, row) end)

    pool = %{pool | jobs: rest}

    case job do
      {:inline, value} ->
        # Projection can discover that a row needs coordinator-only handling.
        pool
        |> buffer(id, {value, %{}, nil, 0, :erlang.external_size(value)})
        |> fill(project, slots)

      work when is_function(work, 0) ->
        pool |> launch(id, kind, work) |> fill(project, slots)
    end
  end

  defp launch(pool, id, kind, job) do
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
    Budget.peak_stage("#{pool.stage}_peak_tasks", map_size(running))
    %{pool | running: running}
  end

  defp take(pool, :zero, _, _), do: {:zero, false, pool}
  defp take(pool, :inline, _, _), do: {nil, true, pool}

  defp take(pool, kind, id, project) do
    case Map.pop(pool.ready, id) do
      {nil, _} ->
        pool |> collect() |> fill(project, pool.workers) |> take(kind, id, project)

      {{result, stages, start, us, bytes}, ready} ->
        prefix =
          case kind do
            :booked -> "booked_"
            :idle -> "worker_"
            :horizon -> ""
          end

        for {name, value} <- stages, do: Budget.count_stage(prefix <> name, value)
        if is_nil(result), do: Budget.count_stage("#{kind}_serial_fallbacks")
        if start, do: record(id, kind, start, us)
        {result, is_nil(start), %{pool | ready: ready, bytes: pool.bytes - bytes}}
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
        Budget.count_stage("#{pool.stage}_worker_timeouts")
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

    buffer(%{pool | running: running}, id, reply)
  end

  defp buffer(pool, id, reply) do
    ready = Map.put(pool.ready, id, reply)
    bytes = pool.bytes + elem(reply, 4)
    Budget.peak_stage("#{pool.stage}_peak_buffer_bytes", bytes)
    Budget.peak_stage("#{pool.stage}_peak_buffer_count", map_size(ready))
    %{pool | ready: ready, bytes: bytes}
  end
end
