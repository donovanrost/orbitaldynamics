defmodule Orbital.MissionAnalysis.SparseDiscovery.Worker do
  @moduledoc false

  @clock {__MODULE__, :profile}

  @doc false
  def profile(fun) do
    previous = Process.put(@clock, {System.monotonic_time(:microsecond), %{}})

    try do
      case fun.() do
        {:ok, report, timings} ->
          {_, counters} = Process.get(@clock)
          {:ok, report, Map.merge(timings, counters)}

        error ->
          error
      end
    after
      if previous, do: Process.put(@clock, previous), else: Process.delete(@clock)
    end
  end

  @doc false
  def with_observer(observer, run) do
    prior = Process.put({__MODULE__, :observer}, observer)

    try do
      run.()
    after
      Process.put({__MODULE__, :observer}, prior)
    end
  end

  def observe(rows, acc) do
    if observer = Process.get({__MODULE__, :observer}) do
      {start, counters} = Process.get(@clock)

      observer.(
        rows,
        acc,
        Map.put(counters, "elapsed_ms", (System.monotonic_time(:microsecond) - start) / 1000)
      )
    end
  end

  defp observed(key) do
    if profile = Process.get(@clock) do
      {start, counters} = profile

      unless Map.has_key?(counters, key) do
        elapsed = (System.monotonic_time(:microsecond) - start) / 1000
        Process.put(@clock, {start, Map.put(counters, key, elapsed)})
      end
    end
  end

  defp open_slot(start, job, outstanding) do
    worker = start.(job)

    prepared(outstanding)
    {:ok, worker}
  rescue
    error -> {:failed, {error, __STACKTRACE__}}
  end

  defp prepared(outstanding) do
    if profile = Process.get(@clock) do
      {origin, counters} = profile

      counters =
        counters
        |> Map.update("prepared_spacecraft", 1, &(&1 + 1))
        |> Map.update("peak_prepared_outstanding", outstanding, &max(&1, outstanding))

      Process.put(@clock, {origin, counters})
    end
  end

  def prepare(fun) do
    if profile = Process.get(@clock) do
      {start, counters} = profile
      {us, asset} = :timer.tc(fun)

      ms = us / 1000

      counters =
        counters
        |> Map.update("trajectory_preparation_ms", ms, &(&1 + ms))
        |> Map.update("max_spacecraft_preparation_ms", ms, &max(&1, ms))

      Process.put(@clock, {start, counters})

      asset
    else
      fun.()
    end
  end

  # Keep the projected sampler and its process-local checkpoint/certificate
  # caches alive while the coordinator issues a credit for each return.
  def stream(jobs, capacity, depth, start, reserve, options \\ []) do
    buffer? = Keyword.get(options, :buffer_results, false) and is_integer(depth) and depth > 1

    Stream.resource(
      fn -> {jobs, [], 0} end,
      fn {remaining, slots, used} ->
        active =
          if buffer?,
            do: Enum.count(slots, fn {_, worker, _} -> worker != nil end),
            else: length(slots)

        case {remaining, slots} do
          # Grant the sole pending slot before preparing another spacecraft,
          # both at startup and whenever the window drains to one new plan.
          {[_ | _], [{_, _, :plan}]} ->
            advance(remaining, slots, used, capacity, depth, reserve)

          {[{asset, _} = job | rest], _} when active < capacity ->
            case open_slot(start, job, active + 1) do
              {:ok, worker} -> {[], {rest, slots ++ [{asset.id, worker, :plan}], used}}
              failure -> {[], {[], slots ++ [{asset.id, nil, failure}], used}}
            end

          {_, [{_, nil, {:ready, row}} | tail]} ->
            {[row], {remaining, tail, used}}

          {[], []} ->
            {:halt, {[], [], used}}

          _ ->
            if buffer? and remaining != [] and length(slots) < capacity * depth and
                 Enum.all?(slots, &final?/1) do
              buffer_result(remaining, slots, used)
            else
              advance(remaining, slots, used, capacity, depth, reserve)
            end
        end
      end,
      fn {_, slots, _} -> Enum.each(slots, fn {_, worker, _} -> close(worker) end) end
    )
  end

  # Each final grant occupies one credit, even after its result arrives. With
  # a spare credit the next spacecraft can start before the coordinator folds
  # a completed row. Leave multi-batch workers on the normal refill path.
  defp final?({_, nil, {:ready, _}}), do: true
  defp final?({_, _, {[_], 1, 0}}), do: true
  defp final?(_), do: false

  defp buffer_result(remaining, [{_, head, _} | _] = slots, used) do
    tokens = for {_, %{token: token}, _} <- slots, into: %{}, do: {token, true}
    %{monitor: monitor, token: first} = head

    # Leave exceptions, failed results and exits in the mailbox until their
    # manifest position. A successful result precedes its own DOWN message.
    receive do
      {^first, :result, {_, row} = result} when elem(row, 0) != :ok ->
        consume(remaining, slots, used, result)

      {token, :result, {busy, row}} when is_map_key(tokens, token) and elem(row, 0) == :ok ->
        observed("first_result_ms")

        updated =
          Enum.map(slots, fn
            {id, %{token: ^token} = worker, {[{cost, us}], 1, 0}} ->
              close(worker)
              {id, nil, {:ready, {:charged, {:ok, row}, cost, us, busy}}}

            other ->
              other
          end)

        {[], {remaining, updated, used}}

      {^first, :raised, error, stack} ->
        reraise(error, stack)

      {:DOWN, ^monitor, :process, _, reason} ->
        throw({:admission_failure, {:discovery_worker_exit, reason}})
    end
  end

  defp advance(_, [{_, nil, {:failed, {error, stack}}} | _], _, _, _, _),
    do: reraise(error, stack)

  defp advance(remaining, [{_, worker, :finished} | tail], used, _, _, _) do
    close(worker)
    {[], {remaining, tail, used}}
  end

  defp advance(remaining, slots, used, capacity, depth, reserve) do
    case Enum.split_while(slots, fn {_, _, state} -> state != :plan end) do
      {before, [{id, worker, :plan} | tail]} ->
        case plan_or_result(worker, before) do
          {:result, result} ->
            consume(remaining, slots, used, result)

          {:plan, costs} ->
            total = reserve.(id, costs, used)
            count = length(costs)
            # Legacy admission bounded work but allowed a whole asset's results
            # to be returned together. Preserve that concurrency and memory model.
            grants = if depth == :all, do: count, else: 1
            Enum.each(1..grants, fn _ -> grant(worker) end)

            {[],
             {remaining, before ++ [{id, worker, {costs, grants, count - grants}} | tail], total}}
        end

      {_, []} ->
        slots =
          if depth == :all do
            slots
          else
            outstanding =
              Enum.sum(
                for {_, _, state} <- slots do
                  case state do
                    {:ready, _} -> 1
                    {_, granted, _} -> granted
                    _ -> 0
                  end
                end
              )

            refill(slots, capacity * depth - outstanding)
          end

        [{_, worker, _} | _] = slots
        consume(remaining, slots, used, await(worker, :result))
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

  # A completed head frees a slot even if a later worker is still building its
  # screen. Only race the final grant, preserving reservation and result order.
  defp plan_or_result(%{token: plan, monitor: monitor}, [
         {_, %{token: head, monitor: head_monitor}, {[_], 1, 0}} | _
       ]) do
    receive do
      {^plan, :plan, costs} ->
        {:plan, costs}

      {^head, :result, result} ->
        {:result, result}

      {token, :raised, error, stack} when token == head or token == plan ->
        reraise(error, stack)

      {:DOWN, ref, :process, _, reason} when ref == head_monitor or ref == monitor ->
        throw({:admission_failure, {:discovery_worker_exit, reason}})
    end
  end

  defp plan_or_result(worker, _), do: {:plan, await(worker, :plan)}

  defp consume(
         remaining,
         [{id, worker, {[{cost, us} | rest], granted, pending}} | tail],
         used,
         {busy_us, row}
       ) do
    observed("first_result_ms")
    state = if rest == [], do: :finished, else: {rest, granted - 1, pending}
    {[{:charged, {:ok, row}, cost, us, busy_us}], {remaining, [{id, worker, state} | tail], used}}
  end

  def start(worker, prepare) do
    owner = self()
    token = make_ref()

    {pid, monitor} =
      Node.spawn_monitor(worker, fn ->
        worker_pid = self()
        # A worker may be computing without receiving messages when its caller dies.
        spawn(fn ->
          caller_monitor = Process.monitor(owner)
          worker_monitor = Process.monitor(worker_pid)

          receive do
            {:DOWN, ^caller_monitor, :process, ^owner, _} -> Process.exit(worker_pid, :kill)
            {:DOWN, ^worker_monitor, :process, ^worker_pid, _} -> :ok
          end
        end)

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

  defp grant(%{pid: pid, token: token}) do
    observed("first_grant_ms")
    send(pid, {token, :run})
  end

  defp close(nil), do: :ok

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
