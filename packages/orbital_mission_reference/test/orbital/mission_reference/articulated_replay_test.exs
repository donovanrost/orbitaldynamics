defmodule Orbital.MissionReference.ArticulatedReplayTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionReference.ArticulatedReplayFixture, as: Replay
  alias Orbital.MissionAnalysis.Native

  if System.get_env("ORBITAL_TEST_PLATFORM_NIF") do
    @tag :integration
    @tag timeout: 180_000
    test "articulated reports and debits survive a placement swap and loss before publication" do
      path = System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF")
      unless Native.available?(), do: Native.load!(path)
      expected = for rate <- [1, 2], do: Replay.run(rate, false)
      assert Enum.map([1, 2], &Replay.run(&1, true)) === expected
      [a, b] = for _ <- 1..2, do: peer(path)

      for placement <- [[a, b], [b, a]] do
        tasks =
          Enum.zip_with(placement, [1, 2], fn pid, rate ->
            Task.async(fn -> run(pid, rate) end)
          end)

        assert Task.await_many(tasks, 65_000) === expected
      end

      lost =
        Task.async(fn -> catch_exit(:peer.call(a, Replay, :run, [1, true, true], 65_000)) end)

      wait_for_barrier(a, 3000)
      :ok = :peer.stop(a)
      assert Task.await(lost, 65_000)
      assert run(b, 1) === hd(expected)
    end

    defp run(peer, rate), do: :peer.call(peer, Replay, :run, [rate, true], 60_000)
    defp wait_for_barrier(_, 0), do: flunk("worker did not complete its replay")

    defp wait_for_barrier(peer, n) do
      unless :peer.call(peer, Process, :whereis, [Replay]) do
        Process.sleep(10)
        wait_for_barrier(peer, n - 1)
      end
    end

    defp peer(path) do
      {:ok, pid, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
      on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
      :ok = :peer.call(pid, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :peer.call(pid, Application, :ensure_all_started, [:orbital_mission_reference])
      :ok = :peer.call(pid, Native, :load!, [path])
      pid
    end
  else
    test "the scalar articulated study runs without the optional library" do
      refute Native.available?()
      assert {_, n, _} = Replay.run(1, false)
      assert n > 0
    end
  end
end
