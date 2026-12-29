defmodule Orbital.Contacts.CapacityWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Contacts.{CapacityCase, CapacityWorker}
  alias Orbital.Contacts.ContactPlanning.{ContactAllocation, ContactContention}

  test "two matched workers publish by input order and replay a lost report" do
    first = start_worker()
    second = start_worker()
    assert :peer.call(first, System, :pid, []) != :peer.call(second, System, :pid, [])
    a = Tuple.to_list(CapacityCase.ground(2))
    b = Tuple.to_list(CapacityCase.ground(1))
    [expected_a, expected_b] = Enum.map([a, b], &apply(ContactAllocation, :report, &1))
    assert CapacityWorker.invalid() == {:error, ArgumentError}

    assert {:error, ArgumentError, _} = invalid = CapacityWorker.invalid_contention()

    # Same two partitions and scores as the independent Cargo consumer.
    rows =
      for {id, station, start, score} <- [
            {"a", "s", 0, 1},
            {"b", "s", 1, 3},
            {"c", "s", 2, 2},
            {"d", "t", 3, 4}
          ] do
        %{
          id: id,
          ground_station_id: station,
          spacecraft_id: "sat",
          starts_at_s: start,
          ends_at_s: 5,
          score: score,
          type: :downlink
        }
      end

    report = ContactContention.report(rows)
    resolution = ContactContention.resolution_report(rows, report)

    assert [
             %{
               "group_id" => "station:s:contention:1",
               "selected_contact_id" => "b",
               "deferred_contact_ids" => ["c", "a"]
             },
             %{
               "group_id" => "spacecraft:sat:contention:1",
               "selected_contact_id" => "d",
               "deferred_contact_ids" => ["b", "c", "a"]
             }
           ] = resolution["recommendations"]

    for worker <- [first, second] do
      assert :peer.call(worker, ContactContention, :report, [rows]) === report

      assert :peer.call(worker, ContactContention, :resolution_report, [rows, report]) ===
               resolution

      assert :peer.call(worker, CapacityWorker, :invalid_contention, []) == invalid
      assert :peer.call(worker, CapacityWorker, :identity, []) == CapacityWorker.identity()
      assert :peer.call(worker, CapacityWorker, :invalid, []) == CapacityWorker.invalid()
      assert :peer.call(worker, ContactAllocation, :report, a) === expected_a
    end

    pending = hold(first, a)
    later = :peer.call(second, ContactAllocation, :report, b)
    :publish = :peer.call(first, CapacityWorker, :publish, [])
    completed = [{1, later}, {0, Task.await(pending)}]
    assert Enum.sort(completed) === [{0, expected_a}, {1, expected_b}]

    lost = hold(first, a)
    :ok = :peer.stop(first)
    assert :lost = Task.await(lost)
    assert :peer.call(second, ContactAllocation, :report, a) === expected_a
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_contacts])
    peer
  end

  defp hold(peer, args) do
    task =
      Task.async(fn ->
        try do
          :peer.call(peer, CapacityWorker, :hold, args, 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(peer, Process, :whereis, [:packing_result]))
           end)

    task
  end
end
