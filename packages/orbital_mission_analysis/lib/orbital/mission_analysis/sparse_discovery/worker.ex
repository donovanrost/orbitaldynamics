defmodule Orbital.MissionAnalysis.SparseDiscovery.Worker do
  @moduledoc false

  # Keep the projected sampler and its process-local checkpoint/certificate
  # caches alive while the coordinator issues a credit for each return.
  def stream(jobs, capacity, depth, start, reserve) do
    Stream.resource(
      fn -> {jobs, [], 0} end,
      fn {remaining, slots, used} ->
        case {remaining, slots} do
          {[{asset, _} = job | rest], _} when length(slots) < capacity ->
            {[], {rest, slots ++ [{asset.id, start.(job), :plan}], used}}

          {[], []} ->
            {:halt, {[], [], used}}

          _ ->
            advance(remaining, slots, used, depth, reserve)
        end
      end,
      fn {_, slots, _} -> Enum.each(slots, fn {_, worker, _} -> close(worker) end) end
    )
  end

  defp advance(remaining, slots, used, depth, reserve) do
    case Enum.split_while(slots, fn {_, _, state} -> state != :plan end) do
      {before, [{id, worker, :plan} | tail]} ->
        costs = await(worker, :plan)
        total = reserve.(id, costs, used)
        count = length(costs)
        initial = min(depth, count)
        Enum.each(1..initial, fn _ -> grant(worker) end)

        {[],
         {remaining, before ++ [{id, worker, {:active, costs, count - initial}} | tail], total}}

      {_, []} ->
        consume(remaining, slots, used)
    end
  end

  defp consume(remaining, [{_, worker, :finished} | tail], used) do
    close(worker)
    {[], {remaining, tail, used}}
  end

  defp consume(remaining, [{id, worker, {:resume, costs, pending}} | tail], used) do
    grant(worker)
    {[], {remaining, [{id, worker, {:active, costs, pending - 1}} | tail], used}}
  end

  defp consume(remaining, [{id, worker, {:active, [{cost, us} | rest], pending}} | tail], used) do
    {busy_us, row} = await(worker, :result)

    state =
      cond do
        rest == [] -> :finished
        pending > 0 -> {:resume, rest, pending}
        true -> {:active, rest, 0}
      end

    {[{:charged, {:ok, row}, cost, us, busy_us}], {remaining, [{id, worker, state} | tail], used}}
  end

  def start(worker, prepare) do
    owner = self()
    token = make_ref()

    {pid, monitor} =
      Node.spawn_monitor(worker, fn ->
        watcher = Process.monitor(owner)

        try do
          {prepare_us, {batches, execute}} = :timer.tc(prepare)
          send(owner, {token, :plan, Enum.map(batches, fn {_, cost, us} -> {cost, us} end)})

          batches
          |> Enum.with_index()
          |> Enum.reduce_while(:ok, fn {{requests, _, _}, index}, :ok ->
            receive do
              {^token, :run} ->
                {work_us, result} = :timer.tc(fn -> execute.(requests, index) end)
                busy = work_us + if(index == 0, do: prepare_us, else: 0)
                send(owner, {token, :result, {busy, result}})
                if elem(result, 0) == :ok, do: {:cont, :ok}, else: {:halt, :ok}

              {:DOWN, ^watcher, :process, ^owner, _} ->
                exit(:normal)
            end
          end)
        rescue
          error -> send(owner, {token, :raised, error, __STACKTRACE__})
        end
      end)

    %{pid: pid, monitor: monitor, token: token}
  end

  defp await(%{pid: pid, monitor: monitor, token: token}, kind) do
    receive do
      {^token, ^kind, value} ->
        value

      {^token, :raised, error, stack} ->
        reraise(error, stack)

      {:DOWN, ^monitor, :process, ^pid, reason} ->
        throw({:admission_failure, {:discovery_worker_exit, reason}})
    end
  end

  defp grant(%{pid: pid, token: token}), do: send(pid, {token, :run})

  defp close(%{pid: pid, monitor: monitor, token: token}) do
    # Wait for the sender to exit before flushing any outstanding result.
    # The original monitor may already have delivered its DOWN in await/2.
    stopped = Process.monitor(pid)
    Process.exit(pid, :kill)

    receive do
      {:DOWN, ^stopped, :process, ^pid, _} -> :ok
    end

    Process.demonitor(monitor, [:flush])
    flush(token)
  end

  defp flush(token) do
    receive do
      {^token, _, _} -> flush(token)
      {^token, :raised, _, _} -> flush(token)
    after
      0 -> :ok
    end
  end
end
