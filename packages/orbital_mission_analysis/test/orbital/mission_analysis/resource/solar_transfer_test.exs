defmodule Orbital.MissionAnalysis.Resource.SolarTransferTest do
  use ExUnit.Case, async: true
  alias Orbital.MissionAnalysis.{SolarCases, Budget}
  alias Orbital.MissionAnalysis.Resource.{Battery, PhaseTransfer}

  defp session do
    {:ok, s, _} =
      Battery.prepare(nil, SolarCases.scene(), %{
        "initial_wh" => 10,
        "capacity_wh" => 1000,
        "reserve_wh" => 0,
        "charge_efficiency" => 0.9,
        "discharge_efficiency" => 0.8,
        "phase_load_w" => %{"hold" => 0},
        "generation" => SolarCases.finite_config()
      })

    s
  end

  defp replay(s, model, stop, limit) do
    seg = %{start: 0}
    grid = for t <- 0..5, do: {seg, t, t + 1}
    ctx = %{resource: %{evaluations: 0, policy: %{max_evaluations: limit}}, history: []}

    fetch = fn t, cache ->
      case {t, stop} do
        {3.5, :input} ->
          {:unknown, :missing, cache}

        {3.5, :coverage} ->
          {:ok, SolarCases.input({2, 0, 0}, {1, 0, 0, 0}, 4001), cache}

        {3.5, :depth} ->
          {:ok, SolarCases.input({50, 0, 0}, {1, 0, 0, 0}, t), cache}

        _ ->
          {:ok, SolarCases.input(if(t < 2, do: {-2, 0, 0}, else: {2, 0, 0}), {1, 0, 0, 0}, t),
           cache}
      end
    end

    charge = fn ctx ->
      i = ctx.resource.evaluations
      ctx |> put_in([:resource, :evaluations], i + 1) |> Map.update!(:history, &[i | &1])
    end

    Budget.with_stage_times(fn -> PhaseTransfer.run(grid, seg, s, model, ctx, fetch, charge) end)
  end

  test "certified transfer preserves every charge, first halt, cache and earliest minimum" do
    s = session()
    assert is_nil(PhaseTransfer.prepare(s, false))
    model = PhaseTransfer.prepare(s, true)

    for {reason, count} <- [{nil, 6}, {:input, 3}, {:coverage, 4}, {:depth, 4}] do
      {expected, _} = replay(s, nil, reason, 6)
      {{transfer, ctx} = actual, stages} = replay(s, model, reason, 6)
      assert stages["solar_transfer_batches"] == 1
      assert actual === expected
      assert ctx.resource.evaluations == count
      if reason, do: assert(transfer == nil), else: assert(elem(transfer, 2) == 2)
    end

    {result, stages} = replay(s, model, :input, 3)
    assert result === elem(replay(s, nil, :input, 3), 0)
    refute Map.has_key?(stages, "solar_transfer_batches")
  end
end
