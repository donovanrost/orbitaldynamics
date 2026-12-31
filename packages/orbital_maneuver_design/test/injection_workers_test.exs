defmodule Orbital.ManeuverDesign.InjectionWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.ManeuverDesign.{Injection, InjectionWorker}

  test "placement, interrupted delivery and explicit whole-solve retry preserve ordered evidence" do
    inputs = Enum.map(Injection.cases(), &Injection.input/1)
    expected = Enum.map(inputs, &InjectionWorker.run(&1, false))

    assert Enum.map(expected, fn {_, _, xs, n} -> {length(xs), n} end) ==
             [{7, 7}, {21, 1}, {3, 3}, {1, 1}, {21, 21}, {1, 1}, {1, 1}, {7, 7}]

    verify_placement(inputs, expected)
  end

  test "loss after a refused budget triggers explicit whole-call replay" do
    alias Orbital.ManeuverDesign.BudgetTransfer
    system = BudgetTransfer.system()
    problem = BudgetTransfer.problem(system)

    inputs =
      for selection <- [:refuse, :pass, :duplicate], do: {:budget, system, problem, selection}

    expected = Enum.map(inputs, &InjectionWorker.run(&1, false))

    assert [
             {_, _, {:ok, %{"status" => "fail", "propellant_used_kg" => 10.0}}, _},
             {_, _, {:ok, %{"status" => "pass"}}, _},
             {_, _, {:error, {:duplicate_plan_burn, 1}}, nil}
           ] = expected

    verify_placement(inputs, expected)
  end

  defp verify_placement(inputs, expected) do
    a = worker()
    b = worker()
    assert :peer.call(a, System, :pid, []) != :peer.call(b, System, :pid, [])

    for peers <- [[a, b], [b, a]] do
      actual =
        Enum.zip(inputs, Stream.cycle(peers))
        |> Enum.map(fn {input, peer} ->
          :peer.call(peer, InjectionWorker, :run, [input, false])
        end)

      assert actual === expected
    end

    [first | rest] = inputs

    pending =
      Task.async(fn ->
        try do
          :peer.call(a, InjectionWorker, :run, [first, true], 15_000)
        catch
          :exit, _ -> :lost
        end
      end)

    assert Enum.any?(1..500, fn _ ->
             Process.sleep(5)
             is_pid(:peer.call(a, Process, :whereis, [:targeting_ready]))
           end)

    completed = Enum.map(rest, &:peer.call(b, InjectionWorker, :run, [&1, false]))
    monitor = Process.monitor(a)
    :ok = :peer.stop(a)
    assert_receive {:DOWN, ^monitor, :process, ^a, _}, 5000
    assert :lost = Task.await(pending)
    retry = :peer.call(b, InjectionWorker, :run, [first, false])
    assert [retry | completed] === expected
  end

  defp worker do
    {:ok, peer, _} = :peer.start(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(peer, Application, :ensure_all_started, [:orbital_maneuver_design])
    assert :peer.call(peer, InjectionWorker, :identity, []) === InjectionWorker.identity()
    peer
  end
end
