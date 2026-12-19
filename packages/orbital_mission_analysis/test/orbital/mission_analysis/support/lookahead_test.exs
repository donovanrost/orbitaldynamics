defmodule Orbital.MissionAnalysis.Support.LookaheadTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Budget, Support.Lookahead, Resource.Replay}

  test "a slow first job does not block refill or reorder settlement" do
    rendezvous = :atomics.new(1, [])
    rows = for n <- 1..140, do: {:booked, {n, nil, []}}

    project = fn _, {n, _, _} ->
      fn ->
        if n == 1 do
          # The third job cannot run if a completed second job holds its slot.
          wait_for_refill(rendezvous)
        else
          :atomics.put(rendezvous, 1, n)
        end

        n
      end
    end

    assert Enum.map(Lookahead.stream(rows, 2, project, timeout: 2_000), &elem(&1, 1)) ==
             Enum.to_list(1..140)
  end

  defp wait_for_refill(counter) do
    if :atomics.get(counter, 1) < 3 do
      Process.sleep(1)
      wait_for_refill(counter)
    end
  end

  test "an inline head waits for a compute slot after refill" do
    rows = for {kind, n} <- [idle: 1, inline: 2, idle: 3, idle: 4], do: {kind, {n, nil, []}}
    completed = :atomics.new(1, [])

    project = fn :idle, {n, _, _} ->
      fn ->
        if n != 1 do
          Process.sleep(20)
          :atomics.add(completed, 1, 1)
        end

        n
      end
    end

    for {{n, _, _}, result} <- Lookahead.stream(rows, 2, project) do
      if n == 2 do
        assert is_nil(result)
        assert :atomics.get(completed, 1) >= 1
      else
        assert result == n
      end
    end
  end

  test "a timeout requests inline fallback and leaves no task messages" do
    rows = [{:booked, {"a", nil, []}}]

    {results, stages} =
      Budget.with_stage_times(fn ->
        Lookahead.stream(rows, 2, fn _, _ -> fn -> Process.sleep(:infinity) end end, timeout: 5)
        |> Enum.to_list()
      end)

    assert [{{"a", nil, []}, nil}] = results
    assert stages["resource_worker_timeouts"] == 1
    assert stages["booked_worker_losses"] == 1
    refute_received {:DOWN, _, _, _, _}
  end

  test "shutdown accepts a reply that raced the timeout exactly once" do
    task = Task.async(fn -> :completed end)
    monitor = Process.monitor(task.pid)
    assert_receive {:DOWN, ^monitor, _, _, _}
    assert Lookahead.shutdown(task) == {:ok, :completed}
    refute_received {_, :completed}
  end

  test "a job exceeding either reservation fails closed" do
    assert Replay.check!(8, 8, 8) == :ok
    assert_raise RuntimeError, fn -> Replay.check!(9, 8, 8) end
    assert_raise RuntimeError, fn -> Replay.check!(8, 9, 8) end
  end
end
