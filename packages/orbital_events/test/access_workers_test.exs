defmodule Orbital.Events.AccessWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Events.AccessCase
  alias Orbital.Events.Events.Products

  test "two independent runtimes replay a lost product and preserve failure and publication order" do
    a = worker()
    b = worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])
    {tr, tl} = AccessCase.arc(:tdb, :nominal)
    local = AccessCase.outputs(tr, tl)
    station = [ground_station: AccessCase.site(30), earth_orientation: tl]
    fail = [{:root_max_iterations, 1} | station]
    assert {:error, {:incomplete_event_search, _}} = error = Products.access(tr, fail)
    assert [targets, stations] = mission = AccessCase.mission()
    assert length(targets) == 14 and length(stations) == 14
    assert Enum.take(targets, 2) == [{239.658966, 801.397247}, {6483.853912, 7045.114288}]
    assert hd(stations) == {4859.391632, 5546.589203}
    assert List.last(stations) == {86029.438934, 86400.0}

    for peer <- [a, b] do
      assert :peer.call(peer, AccessCase, :mission, []) === mission
      assert :peer.call(peer, AccessCase, :outputs, [tr, tl]) === local
      assert :peer.call(peer, AccessCase, :identity, [tr, tl]) == AccessCase.identity(tr, tl)
      assert :peer.call(peer, Products, :access, [tr, fail]) === error
    end

    pending = hold(a, tr, station)

    later =
      :peer.call(b, Products, :visibility, [
        tr,
        [target: AccessCase.site(30), earth_orientation: tl]
      ])

    :ok = :peer.call(a, Process, :send, [:access_ready, :publish, []])

    assert Enum.sort([{1, later}, {0, Task.await(pending)}]) === [
             {0, hd(local)},
             {1, Enum.at(local, 1)}
           ]

    lost = hold(a, tr, station)
    :ok = :peer.stop(a)
    assert Task.await(lost) == :lost
    assert :peer.call(b, Products, :access, [tr, station]) === hd(local)
  end

  defp worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_events])
    peer
  end

  defp hold(peer, tr, station) do
    task =
      Task.async(fn ->
        try do
          :peer.call(peer, AccessCase, :hold, [tr, station], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(peer, Process, :whereis, [:access_ready]))
           end)

    task
  end
end
