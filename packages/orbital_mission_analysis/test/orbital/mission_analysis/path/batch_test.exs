defmodule Orbital.MissionAnalysis.Path.BatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{Admission, Budget}
  alias Orbital.MissionAnalysis.Path.Batch
  alias Orbital.MissionAnalysis.Support.SampleMesh

  test "regrouping exact ticks preserves every boundary and a short last interval" do
    for a <- [0.0, 820_500_000.1234567], h <- [0.25, 1.0, 5.0], d <- [0.125, 100.0, 300.125] do
      b = a + d
      assert Batch.regular?(a, b, h)
      n = ceil((b - a) / h) - 1

      assert Enum.to_list(SampleMesh.epochs(a, b, h, [a, b], :path)) ==
               for(i <- 0..n, do: a + i * h) ++ [b]
    end

    refute Batch.regular?(0.1, 600.1, 0.25)
    refute Batch.regular?(0.0, 600.0, 0.1)
  end

  defmodule Grid do
    @behaviour Batch
    def prepare(refinement, _, _, _, _, _), do: {:ok, nil, refinement.ids}
    def check(nil, :reference, _, _, _, _), do: :supported
  end

  defp grid(path, opts) do
    phase = %{
      "kind" => "hold",
      "quaternion_wxyz" => Keyword.get(opts, :q, [1, 0, 0, 0]),
      "angular_velocity_inertial_deg_s" => [0, 0, 0],
      "angular_acceleration_inertial_deg_s2" => [0, 0, 0]
    }

    sampler = Keyword.get(opts, :sampler, &Function.identity/1)

    source = %{
      state_at: sampler,
      path_batch: {Grid, :reference},
      ids: Keyword.get(opts, :ids, ["limb"])
    }

    cache = %{
      path: path,
      path_stage: "hold",
      path_section: phase,
      phase_checks: %{owner: phase},
      path_source: {sampler, source}
    }

    step = Keyword.get(opts, :step, 1.0)
    start = Keyword.get(opts, :start, 0.0)
    ticks = Keyword.get(opts, :ticks, 64)
    asset = %{id: Keyword.get(opts, :id, "a")}
    mode = Keyword.get(opts, :mode, "wait")

    case Batch.interior(
           cache,
           asset,
           mode,
           sampler,
           start,
           start + (ticks + 1) * step,
           step,
           ticks
         ) do
      {:ok, result} -> result.path
      {:resume, index, result} -> {:resume, index, result.path.evaluations}
    end
  end

  test "a retained grid is bounded by asset, source, pose, mode, rules, origin and coverage" do
    policy = %{compact_replay: true, max_cached_results: 256, max_evaluations: 5000}

    empty = %{
      policy: policy,
      evaluations: 0,
      insertions: 0,
      values: %{},
      released_assets: MapSet.new()
    }

    path = grid(empty, [])
    assert grid(path, []) == path
    assert grid(path, step: 2.0, ticks: 32) == path
    assert grid(path, ticks: 80).evaluations == 80

    for opts <- [
          [id: "b"],
          [sampler: &abs/1],
          [q: [0, 1, 0, 0]],
          [mode: "other"],
          [ids: ["beam"]],
          [start: 1.0],
          [step: 1.5]
        ] do
      assert grid(path, opts).evaluations == 128
    end

    rotated = grid(path, id: "b", ticks: 200)
    assert grid(rotated, []).evaluations == 328
    released = Orbital.MissionAnalysis.Path.Runner.release_asset(%{path: path}, "a")
    assert released.path.values == %{}
  end

  test "a hit at a full cache precedes rotation on the next miss" do
    policy = %{compact_replay: true, max_cached_results: 64, max_evaluations: 5000}
    path = grid(%{policy: policy, evaluations: 0, insertions: 0, values: %{}}, [])
    assert grid(path, ticks: 68).evaluations == 68
    assert grid(path, step: 0.5, ticks: 128).evaluations == 192
  end

  defp fleet(mission, path, work) do
    policy = %{max_evaluations: 100, resources: nil, path_constraints: %{max_evaluations: path}}

    {:bounded_schedule, _, times} =
      Budget.with_fleet_counters(%{replay_evaluations: mission}, policy, [node()], fn counter ->
        work.(counter)
        {:bounded_schedule, %{}, %{}}
      end)

    times["replay_callbacks"]
  end

  for {mission, path, expected} <- [
        {100, 12, :path_evaluations},
        {12, 100, :replay_evaluations}
      ] do
    test "concurrent reservations and scalar rejection respect #{expected}" do
      {mission, path, expected} = unquote(Macro.escape({mission, path, expected}))

      counts =
        fleet(mission, path, fn c ->
          ticks =
            1..32
            |> Task.async_stream(fn _ ->
              Budget.with_worker_counters(c, fn ->
                Budget.reserve_ticks(Budget.batch_account(), 2, 2)
              end)
            end)
            |> Enum.sum_by(fn {:ok, n} -> n end)

          assert ticks == 6

          Budget.with_worker_counters(c, fn ->
            assert Budget.reserve_ticks(Budget.batch_account(), 1, 1) == 0
            error = assert_raise Admission.Rejection, fn -> Budget.charge!("path") end
            assert error.budget == expected
            assert error.required == 13
          end)
        end)

      assert counts["path"] == 12
      assert counts["endpoint"] == 0
    end
  end

  test "shrinking across a strided grid resumes at the first unpaid miss" do
    policy = %{compact_replay: true, max_cached_results: 1024, max_evaluations: 5000}
    path = grid(%{policy: policy, evaluations: 0, insertions: 0, values: %{}}, ids: ["a", "b"])

    for paid <- [0, 1, 2, 31, 32, 33, 63] do
      cap = 128 + 2 * paid + 1

      assert {:resume, index, used} =
               grid(put_in(path.policy.max_evaluations, cap),
                 ids: ["a", "b"],
                 step: 0.5,
                 ticks: 128
               )

      assert index == 2 * paid + 1
      assert used == cap - 1
    end
  end

  test "a worker lost between mission and kind acquisition leaves the mission debit in place" do
    fleet(10, 10, fn {_, cells, _, _} = c ->
      # Reproduce the state at the interruption point without timing a kill between two instructions.
      :ok = :atomics.compare_exchange(cells, 1, 0, 6)

      Budget.with_worker_counters(c, fn ->
        assert Budget.reserve_ticks(Budget.batch_account(), 10, 2) == 2
        error = assert_raise Admission.Rejection, fn -> Budget.charge!("attitude") end
        assert error.budget == :replay_evaluations
      end)
    end)
  end

  test "worker death before settlement forfeits all reserved ticks" do
    counts =
      fleet(17, 20, fn c ->
        parent = self()

        {pid, ref} =
          spawn_monitor(fn ->
            Budget.with_worker_counters(c, fn ->
              send(parent, {:reserved, Budget.reserve_ticks(Budget.batch_account(), 64, 2)})
              Process.sleep(:infinity)
            end)
          end)

        assert_receive {:reserved, 8}
        Process.exit(pid, :kill)
        assert_receive {:DOWN, ^ref, :process, ^pid, :killed}

        Budget.with_worker_counters(c, fn ->
          assert Budget.reserve_ticks(Budget.batch_account(), 64, 2) == 0
          Budget.charge!("path")
        end)
      end)

    assert counts["path"] == 17
  end

  test "early retry releases only unstarted decisions from both limits and its tally" do
    counts =
      fleet(10, 10, fn c ->
        assert {:early_replan, :ok, 5} =
                 Budget.with_worker_counters({:early_replan, c}, fn ->
                   account = Budget.batch_account()
                   assert Budget.reserve_ticks(account, 64, 2) == 5
                   Budget.release_suffix(account, 6)
                   Budget.charge!("attitude")
                 end)

        Budget.with_worker_counters(c, fn ->
          assert Budget.reserve_ticks(Budget.batch_account(), 64, 1) == 5
        end)
      end)

    assert counts["path"] == 9
    assert counts["attitude"] == 1
  end
end
