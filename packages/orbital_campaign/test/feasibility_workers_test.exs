defmodule Orbital.Campaign.FeasibilityWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Campaign.FeasibilityWorker

  test "two workers reproduce campaigns and retry a completed but unpublished batch" do
    first = start_worker()
    second = start_worker()
    assert :peer.call(first, System, :pid, []) != :peer.call(second, System, :pid, [])

    for peer <- [first, second] do
      assert :peer.call(peer, FeasibilityWorker, :identity, []) == FeasibilityWorker.identity()
      boundary = :peer.call(peer, FeasibilityWorker, :boundaries, [])
      assert boundary === FeasibilityWorker.boundaries()
      assert hd(boundary)["blocker_reasons"] == ["malformed_downlink_link_budget"]

      for {floor, winner} <- [{0.5, "collect:x:decrease"}, {0.75, nil}] do
        result = :peer.call(peer, FeasibilityWorker, :opportunities, [floor])
        assert result === FeasibilityWorker.opportunities(floor)
        assert result["selected_id"] == winner

        assert Enum.map(result["candidate_feasibility_evaluations"], fn e ->
                 Enum.map(e["threshold_evaluations"], & &1["actual"])
               end) == [[0.2, 0.75], [0.6, 0.75], [0.7, 0.75]]
      end

      for failed <- [false, true] do
        assert :peer.call(peer, FeasibilityWorker, :report, [failed]) ===
                 FeasibilityWorker.report(failed)
      end
    end

    pending =
      Task.async(fn ->
        try do
          :peer.call(first, FeasibilityWorker, :hold, [], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(first, Process, :whereis, [:pending_campaign]))
           end)

    later = :peer.call(second, FeasibilityWorker, :report, [true])
    :ok = :peer.stop(first)
    assert Task.await(pending) == :lost
    retried = :peer.call(second, FeasibilityWorker, :report, [false])

    assert Enum.sort([{1, later}, {0, retried}]) === [
             {0, FeasibilityWorker.report(false)},
             {1, FeasibilityWorker.report(true)}
           ]
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_campaign])
    peer
  end
end
