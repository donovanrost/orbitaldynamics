defmodule Orbital.Bench.AttitudeBaselineTest do
  use ExUnit.Case, async: false
  alias Orbital.Bench.{AttitudeBaseline, AttitudeProbe, AttitudeTrial}

  setup do
    on_exit(&AttitudeProbe.reset/0)
  end

  defp batch(pools, opts) do
    result = AttitudeBaseline.run(pools, :short, 64, opts)
    assert result.status == :complete
    assert Enum.map(result.rows, & &1.index) == Enum.to_list(0..63)

    for pool <- pools do
      rows = Enum.filter(result.rows, &(&1.worker == node(pool)))
      assert rows != []
      assert Enum.sum_by(rows, & &1.timings_us.kernel) > 0
    end

    Enum.map(result.rows, & &1.digest)
  end

  test "local supervised acquisitions repeat in index order" do
    AttitudeBaseline.with_workers(:local, fn pools ->
      digests = batch(pools, lanes: 1)
      assert digests == batch(pools, lanes: 4, chunk: 8, order: {:shuffle, 42})

      if System.get_env("ATTITUDE_EXACT") == "1" do
        for {digest, index} <- Enum.with_index(Enum.take(digests, 16)) do
          file = "../orbital_attitude/test/fixtures/dynamics_baseline/acquisition_#{index}.json"
          assert digest == :json.decode(File.read!(file))["output"]["sha256"]
        end
      end
    end)
  end

  test "a sparse rerun retains the original nadir phase and scientific digest" do
    AttitudeBaseline.with_workers(:local, fn pools ->
      expired = AttitudeBaseline.run(pools, :day, 3, timeout: 0)
      assert expired.failed == [0, 1, 2]
      replay = AttitudeTrial.rerun(expired, [1], pools)
      assert [%{index: 1, status: :ok, digest: digest}] = replay.rows
      assert replay.recipe == expired.recipe

      alias Orbital.Attitude.Baseline.Scenarios
      {model, initial, opts} = Scenarios.nadir(1, 3, 86_400, false)
      {:ok, expected} = Orbital.Attitude.Dynamics.propagate(model, initial, opts)
      assert digest == Scenarios.fingerprint(expected)
    end)
  end

  defp probe(pools, opts \\ []) do
    AttitudeTrial.run(pools, AttitudeProbe, {self(), 4}, [0, 1, 2, 3], opts)
  end

  defp check_rerun(report, pools) do
    assert report.status == :incomplete
    assert Enum.map(report.rows, & &1.index) == [0, 1, 2, 3]
    assert report.failed == Enum.sort(List.flatten(Map.values(report.causes)))
    rerun = AttitudeTrial.rerun(report, report.failed, pools)
    assert rerun.status == :complete
    assert rerun.source == %{id: report.id, build: report.build}
    refute rerun.id == report.id
    reference = probe(pools)
    assert Enum.map(rerun.rows, & &1.index) == report.failed

    for row <- rerun.rows do
      expected = Enum.at(reference.rows, row.index)
      assert {row.status, row.digest} == {expected.status, expected.digest}
    end
  end

  test "finite replies reject duplicate messages and corrupt or misplaced rows" do
    AttitudeBaseline.with_workers(:local, fn pools ->
      for {fault, cause} <- [
            duplicate: :duplicate,
            repeated_row: :duplicate,
            missing: :missing,
            alien: :alien,
            integrity: :integrity,
            incompatible_build: :incompatible_build,
            incompatible_input: :incompatible_input,
            exit: :task_exit
          ] do
        AttitudeProbe.set(fault)
        report = probe(pools, lanes: 1)
        assert report.causes == %{cause => [0]}
        assert Enum.at(report.rows, 1).status == :scenario_error
        if cause == :duplicate, do: assert(is_binary(hd(report.rows).digest))
        AttitudeProbe.reset()
        check_rerun(report, pools)
      end

      AttitudeProbe.set(:missing)
      report = probe(pools, chunk: 3)
      assert report.causes == %{missing: [0]}
      AttitudeProbe.reset()
      check_rerun(report, pools)
      timeout = probe(pools, timeout: 0)
      assert timeout.failed == [0, 1, 2, 3]
      assert Map.keys(timeout.causes) -- [:timeout, :late] == []
      check_rerun(timeout, pools)
      AttitudeProbe.set(:mismatch)
      refused = AttitudeTrial.rerun(timeout, timeout.failed, pools)
      assert refused.causes == %{incompatible_build: [0, 1, 2, 3]}
      AttitudeProbe.reset()
      check_rerun(refused, pools)
      dead = AttitudeBaseline.pool()
      Supervisor.stop(dead)
      lost = probe([dead], lanes: 1)
      assert lost.causes == %{worker_lost: [0], not_dispatched: [1, 2, 3]}
      check_rerun(lost, pools)
    end)
  end

  defp barrier(pools, mode) do
    target = node(hd(pools))
    :erpc.call(target, AttitudeProbe, :set, [:block])
    owner = self()

    ref = make_ref()

    clock = fn ->
      received = System.monotonic_time(:microsecond)
      send(owner, {:received, ref})
      received + if(mode == :late, do: 200_000_000, else: 0)
    end

    task =
      Task.async(fn ->
        AttitudeTrial.run(pools, AttitudeProbe, {owner, 4}, [0, 1, 2, 3], lanes: 2, clock: clock)
      end)

    assert_receive {:ready, worker}, 5000
    assert_receive {:received, ^ref}, 5000
    send(worker, :release)
    result = Task.await(task)
    :erpc.call(target, AttitudeProbe, :reset, [])
    result
  end

  test "completion inversion preserves order and expired replies cannot succeed" do
    AttitudeBaseline.with_workers(:local, fn pools ->
      result = barrier(pools, :reverse)
      assert result.status == :complete
      assert Enum.at(result.rows, 1).received_us <= hd(result.rows).received_us
      late = barrier(pools, :late)
      assert late.causes == %{late: [0, 1, 2, 3]}
      check_rerun(late, pools)
    end)
  end

  @tag :integration
  test "repartitioning across separate VMs preserves all scientific bytes" do
    reference = AttitudeBaseline.with_workers(:local, &batch(&1, lanes: 4))

    AttitudeBaseline.with_workers(3, fn [a, b, _] = pools ->
      assert reference == batch([a], lanes: 1, chunk: 32, order: :descending)
      assert reference == batch([a, b], lanes: 4, chunk: 1)
      assert reference == batch(pools, lanes: 2, chunk: 8, order: {:shuffle, 73})
    end)
  end

  @tag :integration
  test "a live mismatch refuses all work, loss fails assigned work, reruns are separate" do
    AttitudeBaseline.with_workers(:peers, fn [a, b] = pools ->
      target = node(a)
      :erpc.call(target, AttitudeProbe, :set, [:mismatch])
      refused = probe(pools)
      assert refused.refusal == {target, {"implementation.native", "reference", "different"}}
      assert refused.failed == [0, 1, 2, 3]
      :erpc.call(target, AttitudeProbe, :reset, [])
      check_rerun(refused, pools)
      :erpc.call(target, AttitudeProbe, :set, [:duplicate])
      duplicate = probe(pools)
      assert duplicate.causes == %{duplicate: [0]}
      :erpc.call(target, AttitudeProbe, :reset, [])
      check_rerun(duplicate, pools)
      late = barrier(pools, :late)
      assert late.causes == %{late: [0, 1, 2, 3]}
      check_rerun(late, pools)
      :erpc.call(target, AttitudeProbe, :set, [:block])
      owner = self()

      task =
        Task.async(fn ->
          AttitudeTrial.run(pools, AttitudeProbe, {owner, 4}, [0, 1, 2, 3], lanes: 1)
        end)

      assert_receive {:ready, worker}, 5000
      assert node(worker) == target
      :erpc.cast(target, :erlang, :halt, [])
      lost = Task.await(task, 10_000)
      assert lost.causes == %{worker_lost: [0], not_dispatched: [2]}
      check_rerun(lost, [b])
    end)
  end
end
