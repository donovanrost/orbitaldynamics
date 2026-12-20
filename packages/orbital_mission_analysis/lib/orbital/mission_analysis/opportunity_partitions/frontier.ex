defmodule Orbital.MissionAnalysis.OpportunityPartitions.Frontier do
  @moduledoc false
  alias Orbital.MissionAnalysis.{Budget, OpportunityPartitions}

  def with_observer(observer, work) do
    prior = Process.put({__MODULE__, :observer}, observer)

    try do
      work.()
    after
      Process.put({__MODULE__, :observer}, prior)
    end
  end

  # Writer and reader have disjoint reservation counters. The only shared
  # state is the final metadata size, published once after the last append.
  def run(store, assets, wrapper, fold, plan) do
    Budget.assert_fresh_replay!(store.budget.replay_evaluations)
    {:ok, supervisor} = Task.Supervisor.start_link()
    final = :atomics.new(3, [])
    meter = OpportunityPartitions.new_meter()
    ids = Enum.sort(Enum.map(assets, & &1.id))
    ceiling = metadata_bound(store, ids) + 4 * store.budget.result_bytes
    reader = %{store | io: nil, meter: meter, frontier: {:reader, ids, final, ceiling}}
    timing = Budget.timing?()

    task =
      Task.Supervisor.async_nolink(supervisor, fn ->
        try do
          receive do
            :eligible ->
              wrapper.(fn ->
                File.open!(reader.path, [:read, :binary, :raw], fn io ->
                  work = fn -> fold.(%{reader | io: io}) end

                  Budget.with_admission(reader.budget, fn ->
                    {result, stages} =
                      if timing, do: Budget.with_stage_times(work), else: {work.(), %{}}

                    {:ok, result, %{stages: stages}}
                  end)
                end)
              end)
          end
        catch
          kind, reason -> {:failed, kind, reason, __STACKTRACE__}
        end
      end)

    try do
      if observer = Process.get({__MODULE__, :observer}), do: observer.(task.pid)

      case plan.(%{store | frontier: {:writer, task, final, meter}}) do
        {:ok, report, times} ->
          measurements = Process.delete({__MODULE__, task.ref})
          {:ok, report, Map.merge(times, measurements || %{"discovery_overlap" => "joint"})}

        error ->
          error
      end
    after
      Supervisor.stop(supervisor)
      Task.ignore(task)
      Process.delete({__MODULE__, task.ref})
    end
  end

  defp metadata_bound(store, ids) do
    max = 0x7FFF_FFFF_FFFF_FFFF
    counts = Map.new(store.request_info, fn {id, _} -> {id, max} end)

    store.metadata_bytes + :erlang.external_size(counts) +
      Enum.sum_by(ids, &:erlang.external_size({&1, max, max, max}))
  end

  def append(%{frontier: {:writer, task, _, _}} = store, id, previous, last?) do
    if previous <= 12 and store.eligible_count > 12, do: send(task.pid, :eligible)

    if last? do
      range =
        case store.assets do
          [{^id, _, _, _} = range | _] -> range
          _ -> nil
        end

      send(task.pid, {:complete, id, range})
    end

    store
  end

  def finish(%{frontier: {:writer, task, final, _}} = store) do
    :atomics.put(final, 2, now())
    :atomics.put(final, 1, store.metadata_bytes)
    :atomics.put(final, 3, 1)
    # A suspended charge can consume its wakeup before the last range is read.
    send(task.pid, :ranges_complete)
    send(task.pid, :discovered)
    store
  end

  def finish(store), do: store

  # Consumption is in manifest order. Keep only range descriptors until
  # the next lexical id is ready. An empty member closes its slot too.
  def ranges(ids) do
    Stream.unfold({ids, %{}}, fn
      {[], _} ->
        nil

      {[id | rest], ready} ->
        {range, ready} = take(ready, id)
        {range, {rest, ready}}
    end)
    |> Stream.reject(&is_nil/1)
  end

  defp take(ready, id) when is_map_key(ready, id), do: Map.pop!(ready, id)

  defp take(ready, id) do
    receive do
      :ranges_complete -> raise "discovery finished without a range for #{inspect(id)}"
      {:complete, ^id, range} -> {range, ready}
      {:complete, other, range} -> take(Map.put(ready, other, range), id)
    end
  end

  # A charged result already includes each window's request and opportunity
  # ids, both epochs and the packed pair session. The pairs projection drops
  # the row wrapper and evidence. Index tuples copy the ids and two numbers
  # (a computed stop can grow to a float). Each projection fits twice the
  # source ETF including tuple/list framing. Earlier frames are on disk.
  def metadata({:reader, _, final, ceiling}, demand, limit) do
    case :atomics.get(final, 3) do
      0 when ceiling + demand <= limit ->
        0

      0 ->
        started = now()

        receive do
          :discovered ->
            Process.put(:route_suspension, {Process.get(:route_step), now() - started})
            :atomics.get(final, 1)
        end

      1 ->
        :atomics.get(final, 1)
    end
  end

  def measure(work) do
    started = now()
    result = work.()
    {step, suspended} = Process.get(:route_suspension, {:null, 0})

    {result,
     %{
       "discovery_overlap" => "enabled",
       "route_elapsed_ms" => (now() - started) / 1000,
       "route_busy_ms" => (Process.get(:route_busy, 0) - suspended) / 1000,
       "route_suspensions" => if(step == :null, do: 0, else: 1),
       "route_suspended_step" => step,
       "route_suspended_ms" => suspended / 1000,
       "route_reservations" => Enum.reverse(Process.get(:route_reservations, []))
     }}
  end

  def step(meter, work) do
    step = Process.get(:route_step, 0) + 1
    Process.put(:route_step, step)
    {us, result} = :timer.tc(work)
    Process.put(:route_busy, Process.get(:route_busy, 0) + us)

    if step in [1, 10, 50, 100, 250, 500] or rem(step, 1000) == 0 do
      Process.put(:route_reservations, [
        [step, OpportunityPartitions.reserved(meter)] | Process.get(:route_reservations, [])
      ])
    end

    result
  end

  def await(%{frontier: {:writer, task, final, meter}} = store) do
    Budget.assert_fresh_replay!(store.budget.replay_evaluations)

    case Task.await(task, :infinity) do
      {:failed, kind, reason, stack} ->
        :erlang.raise(kind, reason, stack)

      {:ok, {result, times}, %{"replay_evaluations" => used, stages: stages}} ->
        Budget.settle_replay!(used)
        Enum.each(stages, fn {name, n} -> Budget.count_stage(name, n) end)

        times =
          times
          |> Map.merge(OpportunityPartitions.settle_reader(store, meter))
          |> Map.put("route_tail_ms", (now() - :atomics.get(final, 2)) / 1000)

        Process.put({__MODULE__, task.ref}, times)
        result
    end
  end

  defp now, do: System.monotonic_time(:microsecond)
end
