defmodule Orbital.MissionAnalysis.BatteryWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.MissionAnalysis.BatteryReplayCase, as: Trial

  test "two local VMs, reversed completion and explicit retry after worker loss" do
    a = worker()
    b = worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])
    expected = Enum.map([:energy, :circuit], &Trial.run(&1, false))

    for peer <- [a, b] do
      assert :peer.call(peer, Trial, :run, [:energy, false, 3600]) == {:error, :missing_sample, 2}
      assert :peer.call(peer, Trial, :run, [:circuit, true]) === Trial.run(:circuit, true)
    end

    pending = hold(a)
    later = :peer.call(b, Trial, :run, [:circuit, false])
    :publish = :peer.call(a, Trial, :publish, [])

    assert Enum.sort([{1, later}, {0, Task.await(pending)}]) ===
             Enum.with_index(expected, fn x, i -> {i, x} end)

    lost = hold(a)
    :ok = :peer.stop(a)
    assert Task.await(lost) == :lost
    assert :peer.call(b, Trial, :run, [:energy, false]) === hd(expected)
  end

  test "the same workers replay each resource in either order" do
    alias Orbital.MissionAnalysis.{SolarCases, SolarWorker, ThermalFixture, TimelineCase}

    {_, config, _} = hd(ThermalFixture.cases())
    thermal = [ThermalFixture.models(config), [ThermalFixture.segment(0.0, 100.0, 0)], 1.0, false]
    recorder = TimelineCase.inputs(TimelineCase.history(:hand), false, 0.5)

    jobs = [
      {Trial, :run, [:energy, true]},
      {ThermalFixture, :worker_run, [thermal]},
      {TimelineCase, :run, [recorder]},
      {SolarWorker, :run, [0, hd(SolarCases.cases()), SolarWorker.identity()]},
      {Trial, :run, [:circuit, false]}
    ]

    expected = Enum.map(jobs, fn {m, f, args} -> apply(m, f, args) end)
    [_, {_, rows, _}, _, {0, _}, _] = expected
    assert rows > 0

    checks = Enum.zip(jobs, expected)

    for peer <- [worker(), worker()],
        order <- [checks, Enum.reverse(checks)],
        {{m, f, args}, result} <- order do
      assert :peer.call(peer, m, f, args) === result
    end
  end

  defp worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_mission_analysis])
    peer
  end

  defp hold(peer) do
    task =
      Task.async(fn ->
        try do
          :peer.call(peer, Trial, :hold, [:energy], 15000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             :peer.call(peer, Trial, :ready?, [])
           end)

    task
  end
end
