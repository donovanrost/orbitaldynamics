defmodule Orbital.Attitude.AgilityWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Attitude.{AgilityCases, AgilityWorker}

  test "ordered local and two-worker batches, incompatible build and explicit retry" do
    started = not Node.alive?()

    if started do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"agility_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    with_peer(fn first ->
      with_peer(fn second ->
        jobs = [
          {0, AgilityCases.model(:triad), 150},
          {1, AgilityCases.model(:minimax), 30},
          {2, AgilityCases.model(:pinv, 0.01), 150}
        ]

        build = AgilityWorker.identity()
        local = Enum.map(jobs, &AgilityWorker.run(&1, build))
        declared = {4, 2, "declared_rate_cap", "declared_accel_cap"}

        assert [
                 {0,
                  [
                    ^declared,
                    ^declared,
                    {rate, acc, "wheel_momentum:3", "motor_torque:3"},
                    ^declared
                  ], {:ok, _}},
                 {1, _, {:infeasible, %{"reason" => "no_detour_within_window"}}},
                 {2, _, {:ok, _}}
               ] = local

        deg = 180 / :math.pi()
        assert rate == deg * (0.2 * 0.9) / 4
        assert acc == deg * 0.1 * 0.8 / 4
        [a, b, c] = jobs

        refs =
          for {worker, job} <- [{first, c}, {second, b}, {first, a}],
              do: :erpc.send_request(worker, AgilityWorker, :run, [job, build])

        assert Enum.sort(Enum.map(refs, &:erpc.receive_response(&1, 10_000))) === local

        assert catch_error(:erpc.call(first, AgilityWorker, :run, [b, :wrong_build], 10_000))
               |> match_failure()

        assert :erpc.call(second, AgilityWorker, :run, [b, build], 10_000) === Enum.at(local, 1)
      end)
    end)
  end

  defp match_failure({:exception, %ArgumentError{message: "incompatible worker"}, _}), do: true
  defp match_failure(_), do: false

  defp with_peer(fun) do
    {:ok, pid, target} =
      :peer.start_link(%{
        name: :peer.random_name(),
        host: ~c"127.0.0.1",
        longnames: true,
        connection: :standard_io,
        args: [~c"+S", ~c"2:2", ~c"-setcookie", Atom.to_charlist(Node.get_cookie())]
      })

    try do
      :ok = :erpc.call(target, :code, :add_paths, [:code.get_path()])
      {:ok, _} = :erpc.call(target, Application, :ensure_all_started, [:orbital_attitude])
      fun.(target)
    after
      :peer.stop(pid)
    end
  end
end
