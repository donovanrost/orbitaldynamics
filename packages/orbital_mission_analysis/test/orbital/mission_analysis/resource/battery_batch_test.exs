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
