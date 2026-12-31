defmodule Orbital.Replanning.RepairWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Replanning.RepairWorker

  test "reversed placement and retry after loss preserve ordered artifacts and one projected debit" do
    a = start_worker()
    b = start_worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])

    for peer <- [a, b] do
      assert :peer.call(peer, RepairWorker, :identity, []) === RepairWorker.identity()
    end

    expected = Enum.map([:partial, :strategy, :repair], &RepairWorker.report/1)

    for workers <- [[a, b, a], [b, a, b]] do
      assert Enum.zip_with(
               workers,
               [:partial, :strategy, :repair],
               &:peer.call(&1, RepairWorker, :report, [&2])
             ) ===
               expected
    end

    pending =
      Task.async(fn ->
        try do
          :peer.call(a, RepairWorker, :hold, [:partial], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(a, Process, :whereis, [:pending_repair]))
           end)

    later = :peer.call(b, RepairWorker, :report, [:strategy])
    last = :peer.call(b, RepairWorker, :report, [:repair])
    :ok = :peer.stop(a)
    assert Task.await(pending) == :lost
    retried = :peer.call(b, RepairWorker, :report, [:partial])
    assert [retried, later, last] === expected

    assert last["score"] == -86.0
    assert [%{"id" => "a"} = accepted] = retried["activities"]

    assert [
             %{"selected" => true, "candidate_id" => "a"} = winner,
             %{"selected" => false, "candidate_id" => "z"}
           ] = accepted["repair"]["replacement_ranking"]["rows"]

    # The station supplies half the nominal 1 MB/s. Refresh the offer and
    # calendar together when the provider cuts the grant to 30 seconds.
    original = RepairWorker.grant(760.0)
    assert original["link_capacity_report"]["selected_capacity_adjusted_throughput_mb"] == 30.0
    assert accepted["ends_at_s"] == 730.0
    delivered = (730 - 700) * 0.5
    assert winner["link_capacity_pressure_shortfall_mb"] == 60 - delivered

    assert retried["link_capacity_report"]["selected_capacity_adjusted_throughput_mb"] ==
             delivered

    assert [balances] = retried["source_resource_projection_report"]["projected_resources"]
    assert balances["estimated_downlink_mb"] == delivered
    assert balances["projected_storage_used_mb"] == 250 - delivered
    assert balances["projected_downlink_margin"] == (500 - delivered) / 500
    assert {:ok, _} = Orbital.Artifact.Catalog.validate(retried)
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_replanning])
    peer
  end
end
