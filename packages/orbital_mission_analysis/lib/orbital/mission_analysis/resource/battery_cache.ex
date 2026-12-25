defmodule Orbital.MissionAnalysis.Resource.BatteryCache do
  @moduledoc false

  # These labels live only inside one planning invocation. Keep the immutable
  # terms shared on the process heap. Serializing a motion phase expands the
  # entire plan it references, once per phase and again at every cadence.
  def identity(%{module: Orbital.MissionAnalysis.Resource.ThermalNetwork} = model),
    do: {model.initial, model.assumptions, model.session}

  def identity(%{session: %{generation_session: %{electrical: _}}} = model),
    do: {model.initial, model.session}

  def identity(%{session: %{storage: :equivalent_circuit}} = model),
    do: {model.initial, model.session}

  def identity(%{session: %{generation_session: %{drives: drives}}} = model),
    do: {model.initial, model.assumptions, drives}

  def identity(%{session: %{drives: drives}} = model),
    do: {model.initial, model.assumptions, drives}

  def identity(model), do: model.initial

  def prefix(asset, model, segments, boundaries, step, n) do
    rows = segments |> Enum.take(n) |> Enum.map(&Map.drop(&1, [:binding, :profile]))
    {asset.id, model.id, identity(model), step, boundaries, rows}
  end

  # A clock locates a candidate, never establishes identity. A changed pose,
  # phase clock, payload mode, contact grid or cadence requires fresh samples.
  def transfers(segments, steps, boundaries, limit, known, cache, sample) do
    Enum.map_reduce(segments, {%{}, cache}, fn s, {next, ctx} ->
      if s.stop - s.start <= limit do
        clock = {s.start, s.stop}
        identity = {s.replay_identity, s.mode, steps, boundaries}

        {values, ctx} =
          case known[clock] do
            {^identity, values} ->
              Orbital.MissionAnalysis.Budget.count_stage("phase_transfer_hits")
              {values, ctx}

            _ ->
              Enum.map_reduce(steps, ctx, &sample.(s, &1, &2))
          end

        if Enum.any?(values, &is_nil/1),
          do: {nil, {next, ctx}},
          else: {values, {Map.put(next, clock, {identity, values}), ctx}}
      else
        {nil, {next, ctx}}
      end
    end)
  end
end
