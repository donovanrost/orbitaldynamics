defmodule Orbital.Optimization.RankingWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Optimization.RankingWorker

  test "two workers reproduce rankings and retry a completed but unpublished batch" do
    first = start_worker()
    second = start_worker()
    assert :peer.call(first, System, :pid, []) != :peer.call(second, System, :pid, [])

    for peer <- [first, second] do
      assert :peer.call(peer, RankingWorker, :identity, []) == RankingWorker.identity()
      assert :peer.call(peer, RankingWorker, :halfway, [], 15_000) == :ok
      assert :peer.call(peer, RankingWorker, :rounding, []) == [true, true, true]
      assert :peer.call(peer, RankingWorker, :invalid, []) == {:error, ArithmeticError}

      for direction <- [:maximize, :minimize] do
        assert :peer.call(peer, RankingWorker, :report, [direction]) ===
                 RankingWorker.report(direction)
      end
    end

    pending =
      Task.async(fn ->
        try do
          :peer.call(first, RankingWorker, :hold, [], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(first, Process, :whereis, [:ranked_result]))
           end)

    later = :peer.call(second, RankingWorker, :report, [:minimize])
    :ok = :peer.stop(first)
    assert Task.await(pending) == :lost
    retried = :peer.call(second, RankingWorker, :report, [:maximize])

    assert Enum.sort([{1, later}, {0, retried}]) === [
             {0, RankingWorker.report(:maximize)},
             {1, RankingWorker.report(:minimize)}
           ]
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_optimization])
    peer
  end
end
