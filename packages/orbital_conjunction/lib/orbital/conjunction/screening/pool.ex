defmodule Orbital.Conjunction.Screening.Pool do
  @moduledoc false

  # Streaming releases each row before the next assessment. Without a floor
  # the VM repeatedly shrinks the heap below the diagnostic working set.
  def with_heap(fun) do
    {:min_heap_size, old} = Process.info(self(), :min_heap_size)
    Process.flag(:min_heap_size, max(old, 131_072))

    try do
      fun.()
    after
      Process.flag(:min_heap_size, old)
    end
  end

  # The producer may be an enumerable or a push decoder. Backpressure applies
  # to both dispatched work and completed rows waiting behind a slow member.
  def run(1, work, acc, emit, produce) do
    produce.(acc, fn item, a -> emit.(work.(item), a) end)
  end

  def run(n, work, acc, emit, produce) do
    parent = self()
    ref = make_ref()

    tasks =
      for _ <- 1..n, do: Task.async(fn -> with_heap(fn -> worker(parent, ref, work) end) end)

    try do
      state = %{
        ref: ref,
        idle: Enum.map(tasks, & &1.pid),
        sent: 0,
        next: 0,
        ready: %{},
        limit: 4 * n + 1,
        emit: emit,
        acc: acc
      }

      {state, info} = produce.(state, &dispatch/2)
      {drain(state), info}
    after
      Enum.each(tasks, &Task.shutdown(&1, :brutal_kill))
      discard(ref)
    end
  end

  defp worker(parent, ref, work) do
    receive do
      {^ref, index, item} ->
        result =
          try do
            work.(item)
          catch
            kind, reason -> {:raised, kind, reason, __STACKTRACE__}
          end

        send(parent, {ref, self(), index, result})
        worker(parent, ref, work)
    end
  end

  defp dispatch(item, s) when s.idle == [] or s.sent - s.next >= s.limit,
    do: dispatch(item, receive_one(s))

  defp dispatch(item, s) do
    [pid | idle] = s.idle
    send(pid, {s.ref, s.sent, item})
    %{s | idle: idle, sent: s.sent + 1}
  end

  defp receive_one(%{ref: ref} = s) do
    receive do
      {^ref, pid, i, result} ->
        flush(%{s | idle: [pid | s.idle], ready: Map.put(s.ready, i, result)})
    end
  end

  defp flush(s) do
    case Map.pop(s.ready, s.next) do
      {nil, _} -> s
      {{:raised, kind, reason, stack}, _} -> :erlang.raise(kind, reason, stack)
      {row, ready} -> flush(%{s | next: s.next + 1, ready: ready, acc: s.emit.(row, s.acc)})
    end
  end

  defp drain(s) when s.next == s.sent, do: s.acc
  defp drain(s), do: drain(receive_one(s))

  defp discard(ref) do
    receive do
      {^ref, _, _, _} -> discard(ref)
    after
      0 -> :ok
    end
  end
end
