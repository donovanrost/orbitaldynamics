defmodule Orbital.Contacts.NetworkWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Contacts.{NetworkCase, NetworkWorker}
  alias Orbital.Contacts.ContactPlanning.RelayDataPath

  test "workers rebuild plans locally and retry a lost input on the survivor" do
    a = worker()
    b = worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])
    input = NetworkCase.input()
    expected = for release <- [1, 5], do: NetworkWorker.evaluate(input, release)
    assert plain?(input) and plain?(expected)

    for %{summary: report} <- expected do
      assert RelayDataPath.replay(report["rows"], source: report["source"]) === report
      assert {:ok, _} = Orbital.Artifact.Catalog.validate(report)
    end

    for {first, second} <- [{a, b}, {b, a}] do
      pending = hold(first, input)
      later = :peer.call(second, NetworkWorker, :evaluate, [input, 5])
      assert :continue = :peer.call(first, NetworkWorker, :resume, [])
      assert [Task.await(pending), later] === expected
    end

    pending = hold(a, input)
    completed = :peer.call(b, NetworkWorker, :evaluate, [input, 5])
    :ok = :peer.stop(a)
    assert :lost = Task.await(pending)
    retry = :peer.call(b, NetworkWorker, :evaluate, [input, 1])
    assert [retry, completed] === expected
  end

  defp worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_contacts])
    assert :peer.call(peer, NetworkWorker, :identity, []) === NetworkWorker.identity()
    peer
  end

  defp hold(peer, input) do
    pending =
      Task.async(fn ->
        try do
          :peer.call(peer, NetworkWorker, :evaluate, [input, 1, true], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(peer, Process, :whereis, [:network_ready]))
           end)

    pending
  end

  defp plain?(value) when is_map(value), do: plain?(Map.to_list(value))
  defp plain?(value) when is_tuple(value), do: plain?(Tuple.to_list(value))
  defp plain?(value) when is_list(value), do: Enum.all?(value, &plain?/1)
  defp plain?(value), do: is_number(value) or is_atom(value) or is_binary(value)
end
