defmodule Orbital.Attitude.AgilityWorkersTest do
  use ExUnit.Case, async: false
  @moduletag :integration
  alias Orbital.Attitude.{AgilityCases, AgilityWorker, EnvelopeCases, Motion}

  test "ordered local and two-worker batches, incompatible build and explicit retry" do
    started = not Node.alive?()

    if started do
      {_, 0} = System.cmd("epmd", ["-daemon"])
      {:ok, _} = Node.start(:"agility_#{System.pid()}@127.0.0.1", :longnames)
      on_exit(fn -> Node.stop() end)
    end

    with_peer(fn first ->
      with_peer(fn second ->
        stored = EnvelopeCases.model(:triad, {0, 0, 1.0e-5})
        model = Map.put(stored, :radius, 1.0e-5 * 150)
        expected = EnvelopeCases.standalone(model)

        for worker <- [first, second] do
          assert :erpc.call(worker, EnvelopeCases, :standalone, [model], 10_000) === expected
        end

        over = Motion.Agility.new(%{stored.hardware | initial: {0.19, 0, 0}})

        jobs = [
          {0, AgilityCases.model(:triad), 150},
          {1, AgilityCases.model(:minimax), 30},
          {2, AgilityCases.model(:pinv, 0.01), 150},
          {3, stored, 150},
          {4, EnvelopeCases.model(:minimax, {0, 0, 1.0e-5}), 30},
          {5, over, 150}
        ]

        build = AgilityWorker.identity()
        opportunities = AgilityWorker.opportunities(build)

        assert [
                 {:ok, direct},
                 {:ok, %{"keep_out" => %{"status" => "detoured"}}},
                 {:infeasible, %{"reason" => "insufficient_transition_time"}},
                 {:infeasible, %{"reason" => "endpoint_momentum_exceeds_capacity"}}
               ] = opportunities

        refute direct["keep_out"]

        refs =
          for worker <- [first, second],
              do: :erpc.send_request(worker, AgilityWorker, :opportunities, [build])

        for ref <- Enum.reverse(refs),
            do: assert(:erpc.receive_response(ref, 10_000) === opportunities)

        assert catch_error(
                 :erpc.call(first, AgilityWorker, :opportunities, [:wrong_build], 10_000)
               )
               |> match_failure()

        assert :erpc.call(second, AgilityWorker, :opportunities, [build], 10_000) ===
                 opportunities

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
                 {2, _, {:ok, _}},
                 {3, _, {:ok, %{"keep_out" => %{"status" => "detoured"}}}},
                 {4, _, {:infeasible, %{"reason" => "no_detour_within_window"}}},
                 {5, _, {:infeasible, %{"reason" => "endpoint_momentum_exceeds_capacity"}}}
               ] = local

        deg = 180 / :math.pi()
        assert rate == deg * (0.2 * 0.9) / 4
        assert acc == deg * 0.1 * 0.8 / 4
        [a, b, c, d, e, f] = jobs

        refs =
          for {worker, job} <- [
                {first, f},
                {second, e},
                {first, d},
                {second, c},
                {first, b},
                {second, a}
              ],
              do: :erpc.send_request(worker, AgilityWorker, :run, [job, build])

        assert Enum.sort(Enum.map(refs, &:erpc.receive_response(&1, 10_000))) === local

        assert catch_error(:erpc.call(first, AgilityWorker, :run, [d, :wrong_build], 10_000))
               |> match_failure()

        assert :erpc.call(second, AgilityWorker, :run, [d, build], 10_000) === Enum.at(local, 3)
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
