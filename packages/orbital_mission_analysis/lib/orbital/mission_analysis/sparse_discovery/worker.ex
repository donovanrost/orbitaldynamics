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
            advance(remaining, slots, used, capacity, depth, reserve)
        end
      end,
      fn {_, slots, _} -> Enum.each(slots, fn {_, worker, _} -> close(worker) end) end
    )
  end

  defp advance(remaining, [{_, worker, :finished} | tail], used, _, _, _) do
    close(worker)
    {[], {remaining, tail, used}}
  end

  defp advance(remaining, slots, used, capacity, depth, reserve) do
    case Enum.split_while(slots, fn {_, _, state} -> state != :plan end) do
      {before, [{id, worker, :plan} | tail]} ->
        costs = await(worker, :plan)
        total = reserve.(id, costs, used)
        count = length(costs)
        # Legacy admission bounded work but allowed a whole asset's results
        # to be returned together. Preserve that concurrency and memory model.
        grants = if depth == :all, do: count, else: 1
        Enum.each(1..grants, fn _ -> grant(worker) end)
        {[], {remaining, before ++ [{id, worker, {costs, grants, count - grants}} | tail], total}}

      {_, []} ->
        slots =
          if depth == :all do
            slots
          else
            outstanding = Enum.sum(for {_, _, {_, granted, _}} <- slots, do: granted)
            refill(slots, capacity * depth - outstanding)
          end

        consume(remaining, slots, used)
    end
  end

  # Each occupied slot has its first grant. Unused credits float across the
  # pool. Grant in rounds to keep ready workers busy, retaining manifest order
  # for reservations, result consumption and cumulative budget checks.
  defp refill(slots, 0), do: slots

  defp refill(slots, free) do
    {slots, left} =
      Enum.map_reduce(slots, free, fn
        {id, worker, {costs, granted, pending}}, left when pending > 0 and left > 0 ->
          grant(worker)
          {{id, worker, {costs, granted + 1, pending - 1}}, left - 1}

        slot, left ->
          {slot, left}
      end)

    if left == free, do: slots, else: refill(slots, left)
  end

  defp consume(remaining, [{id, worker, {[{cost, us} | rest], granted, pending}} | tail], used) do
    {busy_us, row} = await(worker, :result)
    state = if rest == [], do: :finished, else: {rest, granted - 1, pending}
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
