defmodule Orbital.MissionAnalysis.ThermalBatchTest do
  use ExUnit.Case, async: false
  alias Orbital.MissionAnalysis.{Budget, ThermalFixture}
  alias Orbital.MissionAnalysis.Support.ReplayCache
  alias Orbital.MissionAnalysis.Resource.ThermalNetwork
  import ThermalFixture

  defp level({%{"models" => [%{"levels" => [level]}]}, _}), do: level

  test "compact and detailed batches preserve ordered evidence, counts and checkpoints" do
    for {_, config, _} <- cases(), compact <- [false, true] do
      models = models(config)
      segments = [segment(0.0, 260.0, 1), segment(260.0, 300.0, 0, "idle")]
      replay = fn -> run(models, segments, 1.0, compact) end
      expected = Budget.run(true, nil, replay)
      {actual, stats} = Budget.with_stage_times(replay)
      assert stats["thermal_batch_rows"] == 300
      assert actual === expected

      assert :erlang.term_to_binary(actual, [:deterministic]) ==
               :erlang.term_to_binary(expected, [:deterministic])

      if compact do
        ReplayCache.run(true, fn ->
          checkpoint = fn -> run(models, segments, 1.0, true, mesh: {segments, []}) end
          assert checkpoint.() === expected
          assert checkpoint.() === {elem(expected, 0), 0}
        end)
      end
    end
  end

  test "caller failures and exhausted inner trials stop in order before publishing the suffix" do
    {_, c, _} = hd(cases())
    segments = [segment(0.0, 100.0, 0)]

    sample = fn _, t ->
      send(self(), {:epoch, t})

      if t > 10,
        do: {:error, :missing_state},
        else: {:ok, %{frame: Orbital.Foundation.Frame.earth_inertial_j2000()}}
    end

    assert {:resource_evaluation_failed, :missing_state, ctx} =
             catch_throw(run(models(c), segments, 10.0, true, sample: sample))

    assert ctx.resource.evaluations == 2
    assert_received {:epoch, 15.0}
    refute_received {:epoch, 25.0}

    for {model, segments} <- [
          {models(%{c | "max_substeps_per_interval" => 1}), segments},
          {models(c), [put_in(hd(segments), [:mode, "parameters"], %{})]}
        ] do
      replay = fn -> run(model, segments, 10.0, true) end
      assert replay.() === Budget.run(true, nil, replay)
      assert level(replay.())["status"] == "unknown"
      assert level(replay.())["propagated_interval_count"] == 0
    end
  end

  test "one, bounded and whole-segment calls preserve cumulative outside time" do
    {_, c, _} = hd(cases())
    [m] = models(c)
    seg = segment(0.0, 128.0, 0)

    for size <- [1, 7, 128] do
      {rows, _} =
        Enum.map_reduce(Enum.chunk_every(0..127, size), m.initial, fn indices, state ->
          times = indices ++ [List.last(indices) + 1]

          updates =
            if length(indices) > 1,
              do: ThermalNetwork.precompute(m.session, state, seg, times, 128),
              else: [nil]

          assert length(updates) == length(indices)

          Enum.map_reduce(Enum.zip(indices, updates), state, fn {a, prepared}, state ->
            input = Map.put(seg, :interval_start_s, a)
            expected = ThermalNetwork.step(state, input, 1, m.session)
            if prepared, do: assert(prepared.(state, input, 1) === expected)
            {:ok, next, result} = expected
            {result, next}
          end)
        end)

      assert length(List.flatten(rows)) == 128
    end
  end

  test "fleet counters charge consumed rows and reject the same first excess callback" do
    {_, c, _} = hd(cases())
    job = fn -> run(models(c), [segment(0.0, 100.0, 0)], 10.0, false) end
    expected = Budget.run(true, nil, job)
    cells = :atomics.new(4, [])
    counter = {node(), cells, 11, %{"resource" => 11}}
    {actual, stats} = Budget.with_worker_counters(counter, fn -> Budget.with_stage_times(job) end)
    assert stats["thermal_batch_rows"] == 10
    assert actual === expected
    assert :atomics.get(cells, 4) == 11
    cells = :atomics.new(4, [])

    assert_raise Orbital.MissionAnalysis.Admission.Rejection, fn ->
      Budget.with_worker_counters({node(), cells, 3, %{"resource" => 11}}, job)
    end

    assert :atomics.get(cells, 4) == 3
  end

  defp worker do
    {:ok, p, _} = :peer.start_link(%{connection: :standard_io, args: [~c"+S", ~c"2:2"]})
    :ok = :peer.call(p, :code, :add_paths, [:code.get_path()])
    {:ok, _} = :peer.call(p, Application, :ensure_all_started, [:orbital_mission_analysis])
    p
  end

  @tag :integration
  test "reversed placement on two peers, failed boundary and retry retain exact report identity" do
    a = worker()
    b = worker()

    try do
      refute :peer.call(a, :os, :getpid, []) == :peer.call(b, :os, :getpid, [])
      jobs = for {_, c, _} <- cases(), do: [models(c), [segment(0.0, 100.0, 0)], 10.0, false]
      # The external caller's four held intervals, on the ground grid.
      shared = [
        segment(0.0, 20.0, 0),
        segment(20.0, 30.0, 0, "idle"),
        segment(30.0, 60.0, 0),
        segment(60.0, 70.0, 5)
      ]

      jobs = List.replace_at(jobs, 2, [hd(List.last(jobs)), shared, 10.0, false])
      expected = Enum.map(jobs, &apply(ThermalFixture, :run, &1))
      [pulse, _, heater] = expected
      assert level(pulse)["first_issue"] != :null
      assert level(heater)["final_state"].value["heater_energy_j"] == 500.0

      assert level(heater)["final_state"].value["temperature_k"] == %{"a" => 285.5, "b" => 280.0}

      assert for(sample <- level(heater)["samples"], do: sample["metrics"].value["heater_load_w"]) ==
               [0.0, 10.0, 10.0, 0.0, 10.0, 10.0, 10.0, 0.0]

      for peers <- [[a, b], [b, a]] do
        ordered =
          jobs
          |> Enum.with_index()
          |> Enum.reverse()
          |> Task.async_stream(
            fn {args, i} ->
              {result, rows, charged} =
                :peer.call(Enum.at(peers, rem(i, 2)), ThermalFixture, :worker_run, [args])

              assert rows > 0
              assert charged == elem(result, 1)
              {i, result, ReplayCache.digest(result)}
            end,
            ordered: false,
            max_concurrency: 2
          )
          |> Enum.map(fn {:ok, x} -> x end)
          |> Enum.sort()

        assert ordered === Enum.with_index(expected, fn r, i -> {i, r, ReplayCache.digest(r)} end)
      end

      [models, [seg], step, compact] = hd(jobs)
      bad = put_in(seg, [:mode, "parameters"], %{})

      {failed, 0, 1} =
        :peer.call(a, ThermalFixture, :worker_run, [[models, [bad], step, compact]])

      assert level(failed)["status"] == "unknown"
      assert {^pulse, 10, 11} = :peer.call(b, ThermalFixture, :worker_run, [hd(jobs)])
    after
      :peer.stop(a)
      :peer.stop(b)
    end
  end
end
