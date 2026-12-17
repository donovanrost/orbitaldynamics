defmodule Orbital.MissionAnalysis.Path.Batch do
  @moduledoc """
  Optional compact path evaluator for the interior of a constant mode section.
  The scalar runner owns both endpoints and all published witnesses. A backend
  must decline when it cannot reproduce the sampler, scene or rule semantics.
  """
  alias Orbital.MissionAnalysis.Budget

  @callback prepare(map(), struct(), map(), map(), number(), number()) ::
              {:ok, term(), pos_integer()} | :scalar
  @callback check(term(), :reference | :native, float(), float(), pos_integer()) ::
              :supported | {:issue, non_neg_integer()}

  # Cap the epoch magnitude and require that moving the grid origin to a
  # chunk boundary never loses any of its fractional bits.
  def regular?(a, b, step) do
    a < b and step >= 0.25 and step <= 5 and step * 4 == trunc(step * 4) and
      a >= 0 and b < 1_073_741_824 and a * 8_388_608 == trunc(a * 8_388_608) and
      b * 8_388_608 == trunc(b * 8_388_608)
  end

  # The left endpoint has already established the owner and phase proofs.
  def interior(
        %{
          path_source: {sampler, %{path_batch: {backend, engine}} = refinement},
          path_section: %{"kind" => "hold"} = phase,
          path: %{policy: %{compact_replay: true}},
          phase_checks: %{owner: owner}
        } = cache,
        asset,
        mode,
        state_at,
        start,
        stop,
        step,
        ticks
      )
      when sampler === state_at and owner === phase and ticks >= 32 do
    with true <- regular?(start, stop, step),
         true <-
           is_nil(phase["source_phase"]) and
             phase["angular_velocity_inertial_deg_s"] == [0, 0, 0] and
             phase["angular_acceleration_inertial_deg_s2"] == [0, 0, 0],
         {:ok, prepared, cost} <- backend.prepare(refinement, asset, mode, cache, start, stop),
         required = cost * ticks + length(cache.path.policy.assets[asset.id].rules),
         true <- cache.path.evaluations + required <= cache.path.policy.max_evaluations,
         true <- Budget.batch_allowed?(required) do
      chunks({backend, engine, prepared, cost}, start, step, 1, ticks, 64, cache)
    else
      _ -> :scalar
    end
  end

  def interior(_, _, _, _, _, _, _, _), do: :scalar

  defp chunks(_, _, _, _, 0, _, cache), do: {:ok, cache}

  defp chunks({backend, engine, prepared, cost} = batch, start, step, index, left, size, cache) do
    count = min(size, left)
    charge = count * cost
    Budget.charge_batch!(charge)

    cache =
      update_in(cache.path, fn path ->
        limit = path.policy.max_cached_results
        next = path.evaluations + charge
        # A reservation can step past a cache rotation without landing on it.
        if limit && div(path.evaluations, limit) != div(next, limit),
          do: %{path | evaluations: next, values: %{}},
          else: %{path | evaluations: next}
      end)

    Budget.count_stage(cache.path_stage <> "_" <> Atom.to_string(engine), count)

    case backend.check(prepared, engine, start + index * step, step, count) do
      :supported ->
        chunks(batch, start, step, index + count, left - count, min(512, size * 2), cache)

      {:issue, i} when i >= 0 and i < count ->
        {:issue, index + i, cache}
    end
  end
end
