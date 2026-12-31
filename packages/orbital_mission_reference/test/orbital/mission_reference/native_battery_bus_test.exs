defmodule Orbital.MissionReference.NativeBatteryBusTest do
  # Avoid overlapping the other full-day resource replays on the same schedulers.
  use ExUnit.Case, async: true, group: :fleet_day_replay
  alias Orbital.MissionReference.DirectBusFixture

  if System.get_env("ORBITAL_TEST_PLATFORM_NIF") do
    alias Orbital.MissionAnalysis.Native
    @tag :integration
    @tag timeout: 240_000
    test "direct battery reports and native counts survive placement and lost delivery" do
      unless Native.available?(), do: Native.load!(System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF"))
      jobs = [0.65, 0.95]

      expected =
        for soc <- jobs do
          {bytes, 0} = DirectBusFixture.run(soc, false)
          {^bytes, count} = DirectBusFixture.run(soc, true)
          assert count > 0
          {bytes, count}
        end

      [left, right] = expected
      refute left == right
      a = worker()
      b = worker()
      run = fn worker, soc -> :peer.call(worker, DirectBusFixture, :run, [soc, true], 60_000) end

      for placement <- [[a, b], [b, a]] do
        tasks =
          Enum.zip_with(placement, jobs, fn worker, soc ->
            Task.async(fn -> run.(worker, soc) end)
          end)

        assert Task.await_many(tasks, 65_000) === expected
      end

      lost =
        Task.async(fn ->
          catch_exit(:peer.call(a, DirectBusFixture, :run, [hd(jobs), true, true], 90_000))
        end)

      assert Enum.any?(1..600, fn _ ->
               Process.sleep(100)
               is_pid(:peer.call(a, Process, :whereis, [DirectBusFixture]))
             end)

      :ok = :peer.stop(a)
      assert Task.await(lost, 5000)
      assert catch_exit(run.(a, hd(jobs)))
      assert run.(b, hd(jobs)) === left
    end

    defp worker do
      {:ok, pid, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
      on_exit(fn -> if Process.alive?(pid), do: :peer.stop(pid) end)
      :ok = :peer.call(pid, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :peer.call(pid, Application, :ensure_all_started, [:orbital_mission_reference])
      :ok = :peer.call(pid, Native, :load!, [System.fetch_env!("ORBITAL_TEST_PLATFORM_NIF")])
      pid
    end
  else
    @tag timeout: 180_000
    test "direct battery replay stays scalar without the optional adapter" do
      assert {bytes, 0} = DirectBusFixture.run(0.65, false)
      assert byte_size(bytes) > 0

      assert_raise ArgumentError, "native path kernel is not loaded", fn ->
        DirectBusFixture.run(0.65, true)
      end
    end
  end
end
