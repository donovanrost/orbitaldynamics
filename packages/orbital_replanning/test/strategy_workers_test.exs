defmodule Orbital.Replanning.StrategyWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Replanning.StrategyWorker

  test "reversed placement and retry after loss preserve both ordered artifacts" do
    a = start_worker()
    b = start_worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])

    for peer <- [a, b] do
      assert :peer.call(peer, StrategyWorker, :identity, []) === StrategyWorker.identity()
    end

    expected = Enum.map([10, 20], &StrategyWorker.report/1)

    for workers <- [[a, b], [b, a]] do
      assert Enum.zip_with(workers, [10, 20], &:peer.call(&1, StrategyWorker, :report, [&2])) ===
               expected
    end

    pending =
      Task.async(fn ->
        try do
          :peer.call(a, StrategyWorker, :hold, [10], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(a, Process, :whereis, [:pending_strategy]))
           end)

    later = :peer.call(b, StrategyWorker, :report, [20])
    :ok = :peer.stop(a)
    assert Task.await(pending) == :lost
    retried = :peer.call(b, StrategyWorker, :report, [10])
    assert [retried, later] === expected

    assert Enum.map(retried["branches"], & &1["score_terms"]["mission_value_score"]) == [
             20,
             20,
             20
           ]
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_replanning])
    peer
  end
end
