defmodule Orbital.Link.PassWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Link.{PassCapacity, PassExample, PassWorker}

  test "matched peers replay by input order, reject a mismatch and retry a lost result" do
    first = start_worker()
    second = start_worker()
    assert :peer.call(first, System, :pid, []) != :peer.call(second, System, :pid, [])
    p = PassCapacity.prepare(PassExample.declaration(), PassExample.policy())
    id = PassWorker.identity()
    a = [id, p, :constant]
    b = [id, p, :interrupt]
    expected = Enum.map([a, b], &apply(PassWorker, :run, &1))

    assert Enum.map(expected, &{&1["supported_bits"], &1["evaluation_count"]}) == [
             {2_392_000_000.0, 61},
             {2_311_998_046.875, 89}
           ]

    for peer <- [first, second] do
      assert :peer.call(peer, PassWorker, :identity, []) === id

      assert :peer.call(peer, PassWorker, :run, [:different, p, :constant]) ==
               {:error, :incompatible}

      assert :peer.call(peer, PassWorker, :run, [id, p, :invalid]) ==
               {:error, ArgumentError, "invalid range or elevation"}

      assert Enum.map([a, b], &:peer.call(peer, PassWorker, :run, &1)) === expected
    end

    pending = hold(first, a)
    later = :peer.call(second, PassWorker, :run, b)
    :publish = :peer.call(first, PassWorker, :publish, [])
    completed = [{1, later}, {0, Task.await(pending)}]
    assert Enum.sort(completed) === Enum.with_index(expected, fn pass, index -> {index, pass} end)

    lost = hold(first, b)
    :ok = :peer.stop(first)
    assert Task.await(lost) == :lost
    assert :peer.call(second, PassWorker, :run, b) === later
  end

  defp start_worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_link])
    peer
  end

  defp hold(peer, args) do
    task =
      Task.async(fn ->
        try do
          :peer.call(peer, PassWorker, :hold, [args], 20_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(peer, Process, :whereis, [:pass_result]))
           end)

    task
  end
end
