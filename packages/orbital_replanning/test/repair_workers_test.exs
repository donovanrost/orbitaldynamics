defmodule Orbital.Replanning.RepairWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Replanning.RepairWorker

  test "reversed placement and retry after loss preserve both ordered artifacts" do
    a = start_worker()
    b = start_worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])

    for peer <- [a, b] do
      assert :peer.call(peer, RepairWorker, :identity, []) === RepairWorker.identity()
    end

    expected = Enum.map([:repair, :strategy], &RepairWorker.report/1)

    for workers <- [[a, b], [b, a]] do
      assert Enum.zip_with(
               workers,
               [:repair, :strategy],
               &:peer.call(&1, RepairWorker, :report, [&2])
             ) ===
               expected
    end

    pending =
      Task.async(fn ->
        try do
          :peer.call(a, RepairWorker, :hold, [:repair], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(a, Process, :whereis, [:pending_repair]))
           end)

    later = :peer.call(b, RepairWorker, :report, [:strategy])
    :ok = :peer.stop(a)
    assert Task.await(pending) == :lost
    retried = :peer.call(b, RepairWorker, :report, [:repair])
    assert [retried, later] === expected

    assert retried["score"] == -86.0
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_replanning])
    peer
  end
end
