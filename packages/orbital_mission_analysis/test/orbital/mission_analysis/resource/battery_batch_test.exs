defmodule Orbital.MissionAnalysis.Resource.BatteryBatchTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.BatteryReplayCase, as: CaseData
  alias Orbital.MissionAnalysis.Resource.Battery

  test "hand balances and RC response reach the declared runner with full and compact evidence" do
    {full, 21, 20} = CaseData.run(:energy, false)
    [_, a, b, c, d | _] = full["samples"]
    assert Enum.map([a, b, c, d], & &1["state"]["energy_wh"]) === [59.0, 9.0, 0.0, 100]
    assert b["starts_at_s"] + b["metrics"]["reserve_crossing_offset_s"] == 4608
    assert_in_delta c["state"]["unserved_wh"], 32.8, 1.0e-12
    assert_in_delta d["state"]["curtailed_wh"], 80 / 0.9, 1.0e-12
    {circuit, 18, 17} = CaseData.run(:circuit, false)
    [_, first | _] = circuit["samples"]
    assert_in_delta first["state"]["polarization_v"], 0.05 * (1 - :math.exp(-1)), 1.0e-12
    assert first["metrics"]["capability_crossing_offset_s"] == 0.0

    for {kind, level} <- [energy: full, circuit: circuit] do
      {compact, _, _} = CaseData.run(kind, true)
      assert compact === Map.put(level, "samples", [])
    end

    assert CaseData.run(:energy, false, 3600) == {:error, :missing_sample, 2}
  end

  test "declared replay matches a scalar generation callback including evidence and charges" do
    for compact <- [false, true], kind <- [:energy, :circuit] do
      {level, n, count} = CaseData.run(kind, compact)
      assert count == n - 1
      assert {level, n, nil} === CaseData.run(kind, compact, nil, scalar: true)
    end
  end

  test "unknowns and budgets stop on the original boundary" do
    for compact <- [false, true] do
      {level, 3, nil} = CaseData.run(:energy, compact, nil, gap: true)
      assert level["status"] == "unknown"
      assert level["evaluated_through_s"] == 1800
      assert level["final_state"] == :null
      {unknown, 1, nil} = CaseData.run(:energy, compact, nil, config: %{"reserve_wh" => :null})
      assert unknown["status"] == "unknown"
      assert unknown["propagated_interval_count"] == 0
      {cold, 1, nil} = CaseData.run(:circuit, compact, nil, config: %{"temperature_k" => 262})
      assert cold["status"] == "unknown"

      assert CaseData.run(:energy, compact, nil, budget: 2) ==
               {:error, :resource_evaluation_budget_exhausted, 2}
    end
  end

  test "lookahead respects work, admission and fleet charging at consumption" do
    alias Orbital.MissionAnalysis.Budget
    run = fn scalar -> CaseData.run(:energy, true, nil, scalar: scalar) end
    {expected, 21, nil} = run.(true)

    work = fn limit, scalar ->
      Budget.run(true, %{"max_evaluations" => limit}, fn ->
        try do
          run.(scalar)
        catch
          :planning_work_budget_exhausted -> {:exhausted, Budget.counts()["resource"]}
        end
      end)
    end

    admission = fn limit, scalar ->
      try do
        Budget.with_admission(%{replay_evaluations: limit}, fn -> run.(scalar) end)
      rescue
        e in Orbital.MissionAnalysis.Admission.Rejection -> e
      end
    end

    assert work.(21, false) === {expected, 21, 20}
    assert admission.(21, false) === {expected, 21, 20}
    assert work.(18, false) == {:exhausted, 18}
    assert work.(18, false) === work.(18, true)
    assert %Orbital.MissionAnalysis.Admission.Rejection{} = admission.(18, false)
    assert admission.(18, false) === admission.(18, true)
    cells = :atomics.new(4, [])
    counter = {node(), cells, 21, %{"resource" => 21}}
    assert Budget.with_worker_counters(counter, fn -> run.(false) end) === {expected, 21, 20}
    assert :atomics.get(cells, 1) == 21
    assert :atomics.get(cells, 4) == 21
  end

  test "targeted randomized forcing exercises every discharge reason and charge clamp" do
    :rand.seed(:exsss, {71, 5, 23})

    for {reason, soc, temp, cutoff, rating, g} <- [
          {"current", 0.6, 298, 3, 1, 0},
          {"cutoff", 0.65, 298, 3, 50, 0},
          {"peak", 0.65, 298, 1, 50, 0},
          {"temperature", 0.6, 263, 3, 1, 0},
          {"temperature", 0.6, 320, 3, 1, 0},
          {"empty", 0.0, 298, 3, 1, 0},
          {:cv, 0.95, 298, 3, 1, 100},
          {:ceiling, 1.0, 298, 3, 1, 100}
        ] do
      c =
        CaseData.config(:circuit)
        |> Map.merge(%{"initial_soc" => soc, "temperature_k" => temp})
        |> put_in(["cell", "discharge_window_k"], [270, 310])
        |> put_in(["cell", "discharge_a"], rating)
        |> put_in(["cell", "min_v"], cutoff)
        |> put_in(["generation", "power_w"], g)

      {:ok, s, _} = Battery.prepare(nil, nil, c)
      rows = for i <- 0..19, do: CaseData.interval(i, i + 1, 50 + :rand.uniform() * 10)
      initial = Battery.initial(s)
      batch = Battery.Batch.prepare(rows, initial, s)
      assert length(batch) == 20

      Enum.zip(rows, batch)
      |> Enum.reduce(initial, fn {{seg, a, b}, prepared}, state ->
        {:ok, next, r} = Battery.step(state, Map.put(seg, :epoch_s, (a + b) / 2), b - a, s)
        assert Battery.Batch.result(prepared, state, s) === {next, r}

        case reason do
          :cv ->
            assert r.metrics["cv_substeps"] > 0

          :ceiling ->
            assert next["soc"] == 1 and r.metrics["current_a"] == 0 and next["curtailed_wh"] > 0

          _ ->
            assert List.last(r.checks).details["reason"] == reason
        end

        next
      end)
    end
  end

  test "integer capacity equality and empty clip preserve term types" do
    :rand.seed(:exsss, {37, 19, 2})

    for _ <- 1..20 do
      g = :rand.uniform(20)

      c =
        CaseData.config(:energy)
        |> Map.merge(%{"charge_efficiency" => 1, "initial_wh" => 100 - g})
        |> put_in(["generation", "power_w"], g)

      {:ok, s, _} = Battery.prepare(nil, nil, c)
      initial = Battery.initial(s)
      rows = [CaseData.interval(0, 3600, 0), CaseData.interval(3600, 7200, 200 + g)]
      [charge, drain] = Battery.Batch.prepare(rows, initial, s)
      {full, r} = Battery.Batch.result(charge, initial, s)
      assert full["energy_wh"] === 100

      assert {:ok, full, r} ===
               Battery.step(initial, Map.put(elem(hd(rows), 0), :epoch_s, 1800), 3600, s)

      {empty, r} = Battery.Batch.result(drain, full, s)
      assert empty["energy_wh"] === 0.0

      assert {:ok, empty, r} ===
               Battery.step(full, Map.put(elem(List.last(rows), 0), :epoch_s, 5400), 3600, s)
    end
  end

  test "prepared rows retain the scalar state, checks, margins and metrics exactly" do
    :rand.seed(:exsss, {31, 49, 61})

    for kind <- [:energy, :circuit], g <- [0, 1.0, 10, 10.5], phase <- [0, 0.2] do
      c =
        CaseData.config(kind)
        |> put_in(["generation", "power_w"], g)
        |> put_in(["phase_load_w", "activity"], phase)

      c =
        if kind == :energy,
          do:
            Map.merge(c, %{
              "max_charge_bus_w" => 4,
              "max_discharge_bus_w" => 7,
              "charge_efficiency" => 1
            }),
          else: c

      {:ok, s, _} = Battery.prepare(nil, nil, c)
      loads = [0, 1, 10, 11, 2.0, 11.0] ++ for _ <- 1..100, do: :rand.uniform() * 12
      rows = for {l, i} <- Enum.with_index(loads), do: CaseData.interval(i * 30, (i + 1) * 30, l)
      initial = Battery.initial(s)
      batch = Battery.Batch.prepare(rows, initial, s)
      assert length(batch) == length(rows)

      Enum.zip(rows, batch)
      |> Enum.reduce(initial, fn {{seg, a, b}, prepared}, state ->
        {:ok, next, r} = Battery.step(state, Map.put(seg, :epoch_s, (a + b) / 2), b - a, s)
        assert Battery.Batch.result(prepared, state, s) === {next, r}
        next
      end)
    end
  end
end
