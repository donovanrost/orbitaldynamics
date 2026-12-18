defmodule Orbital.MissionAnalysis.Resource.Lookahead do
  @moduledoc false
  alias Orbital.MissionAnalysis.Budget

  # Keep a slot for the coordinator until the last serial assessment. Each
  # outstanding task owns one slot even after its result reaches the mailbox.
  def stream(rows, eligible?, workers, project) do
    {idle, serial} = Enum.split_with(rows, eligible?)

    last =
      case List.last(serial) do
        nil -> nil
        {id, _, _} -> id
      end

    Stream.resource(
      fn ->
        {:ok, supervisor} = Task.Supervisor.start_link()
        %{supervisor: supervisor, rows: rows, idle: idle, tasks: %{}, meter: :atomics.new(3, [])}
      end,
      fn
        %{rows: []} = pool ->
          {:halt, pool}

        %{rows: [{id, _, _} = row | rest]} = pool ->
          slots = if last && id <= last, do: workers - 1, else: workers
          pool = fill(pool, slots, project)
          {task, tasks} = Map.pop(pool.tasks, id)
          proof = if task, do: await(task, pool.meter)
          {[{row, proof}], %{pool | rows: rest, tasks: tasks}}
      end,
      fn pool ->
        for {_, task} <- pool.tasks, do: Task.shutdown(task, :brutal_kill)
        Supervisor.stop(pool.supervisor)
        Budget.count_stage("idle_discarded_us", :atomics.get(pool.meter, 2))
        Budget.count_stage("idle_peak_buffer_bytes", :atomics.get(pool.meter, 3))
      end
    )
  end

  defp fill(%{idle: []} = pool, _, _), do: pool
  defp fill(%{tasks: tasks} = pool, slots, _) when map_size(tasks) >= slots, do: pool

  defp fill(%{idle: [{id, asset, _} | rest], meter: meter} = pool, slots, project) do
    # Projection happens before spawning so the worker never receives the fleet.
    job = project.(asset)

    task =
      Task.Supervisor.async_nolink(pool.supervisor, fn ->
        {us, {proof, stages}} = :timer.tc(fn -> Budget.with_stage_times(job) end)
        bytes = :erlang.external_size(proof)
        live = :atomics.add_get(meter, 1, bytes)
        :atomics.add(meter, 2, us)
        peak(meter, live)
        {proof, stages, us, bytes}
      end)

    tasks = Map.put(pool.tasks, id, task)
    Budget.peak_stage("idle_peak_tasks", map_size(tasks))
    fill(%{pool | idle: rest, tasks: tasks}, slots, project)
  end

  defp peak(meter, live) do
    prior = :atomics.get(meter, 3)

    if live > prior and :atomics.compare_exchange(meter, 3, prior, live) != :ok,
      do: peak(meter, live)
  end

  defp await(task, meter) do
    result =
      Task.yield(task, 60_000) ||
        (
          Budget.count_stage("idle_worker_timeouts")
          Task.shutdown(task, :brutal_kill)
        )

    case result do
      {:ok, {proof, stages, us, bytes}} ->
        :atomics.sub(meter, 1, bytes)
        :atomics.sub(meter, 2, us)
        Budget.count_stage("idle_worker_us", us)
        for {name, value} <- stages, do: Budget.count_stage("worker_" <> name, value)
        if is_nil(proof), do: Budget.count_stage("idle_serial_fallbacks")
        proof

      _ ->
        Budget.count_stage("idle_serial_fallbacks")
        nil
    end
  end
end
