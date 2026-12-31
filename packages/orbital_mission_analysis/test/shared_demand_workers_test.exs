defmodule Orbital.MissionAnalysis.SharedDemandWorkersTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.SharedDemandCase, as: Trial
  @moduletag :integration

  defp worker(name) do
    {:ok, peer, worker} =
      :peer.start(%{
        name: name,
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    on_exit(fn -> if Process.alive?(peer), do: :peer.stop(peer) end)
    :ok = :erpc.call(worker, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :erpc.call(worker, Application, :ensure_all_started, [:orbital_mission_analysis])
    {peer, worker}
  end

  test "ordered discovery and whole-call replay survive changed placement" do
    unless Node.alive?() do
      epmd = System.find_executable("epmd") || Path.join([:code.root_dir(), "bin", "epmd"])
      {_, 0} = System.cmd(epmd, ["-address", "127.0.0.1", "-daemon"])
      {:ok, _} = Node.start(:"shared_demand_test@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    {peer, a} = worker(:demand_a)
    {_, b} = worker(:demand_b)

    for n <- [3, 16] do
      input = Trial.inputs(n)
      assert {:ok, report} = expected = Trial.run(input, [node()])
      assert report["activities"] != []
      assert report["scheduling_search"]["demand"]["weighted_score"] > 0
      for nodes <- [[a, b], [b, a]], do: assert(Trial.run(input, nodes) === expected)

      for worker <- [a, b],
          do: assert(:erpc.call(worker, Trial, :run, [input, [worker]]) === expected)
    end

    saved = :erlang.term_to_binary(Trial.inputs(16))
    input = :erlang.binary_to_term(saved, [:safe])
    {:ok, expected} = Trial.run(input, [node()])
    digest = :crypto.hash(:sha256, :erlang.term_to_binary(expected, [:deterministic]))
    observer = self()

    task =
      Task.async(fn ->
        try do
          :erpc.call(a, Trial, :hold, [input, observer], 20_000)
        catch
          :error, {:erpc, reason} -> {:lost, reason}
        end
      end)

    assert_receive {:ready, ^a, ^digest}, 15_000
    :ok = :peer.stop(peer)
    assert {:lost, :noconnection} = Task.await(task, 15_000)

    assert {:ok, ^expected} =
             :erpc.call(b, Trial, :run, [:erlang.binary_to_term(saved, [:safe]), [b]])
  end
end
