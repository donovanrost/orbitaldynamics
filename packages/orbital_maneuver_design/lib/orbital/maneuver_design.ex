defmodule Orbital.ManeuverDesign do
  @moduledoc "Local equality targeting for scheduled spacecraft maneuvers."
  alias Orbital.ManeuverDesign.{Native, Plan, Problem}

  @doc "Corrects burn controls until every goal is inside its own tolerance."
  def solve(%Problem{} = p, opts \\ []) do
    start = System.monotonic_time(:microsecond)
    limit = Keyword.get(opts, :max_iterations, 16)

    with true <- is_integer(limit) and limit >= 0,
         {:ok, ctx, x} <- Problem.prepare(p),
         {:ok, ev} <- Problem.evaluate(ctx, x) do
      controls = for c <- p.controls, do: {c.lower / 1, c.upper / 1, c.scale / 1, c.max_step / 1}
      tolerances = for goal <- p.goals, do: goal.tolerance / 1
      setup = {controls, tolerances, min(limit, 0xFFFFFFFFFFFFFFFF), Enum.map(x, &(&1 / 1))}
      small = length(controls) * length(tolerances) <= 256

      step =
        if small, do: Native.start_small(setup, rows(ev)), else: Native.start(setup, rows(ev))

      state = %{
        ctx: ctx,
        small: small,
        start: start,
        propagation_us: ev.propagation_us,
        history: [],
        x: x,
        ev: ev,
        last: nil
      }

      drive(step, state, nil)
    else
      false -> failure(:invalid_iteration_limit, [])
      {:error, reason} -> failure(reason, [])
    end
  end

  defp rows(ev), do: Enum.map(ev.rows, &{&1.residual, &1.gradient})

  defp drive(:arithmetic, _, _), do: raise(ArithmeticError)
  defp drive(:invalid, _, _), do: raise(ArgumentError, "invalid targeting evaluation")

  defp drive({accepted, merit, evaluations, action}, state, trial) do
    state =
      case accepted do
        nil ->
          state

        {previous, alpha, norm, rank, ratio, active} ->
          {x, ev} = trial

          row = %{
            entry(state, previous)
            | alpha: alpha,
              step_norm: norm,
              rank: rank,
              pivot_ratio: ratio,
              active_bounds: keys(state, active)
          }

          %{state | history: [row | state.history], x: x, ev: ev, last: nil}
      end

    case action do
      {:evaluate, pending, point} ->
        evaluate(state, pending, point)

      :converged ->
        history = Enum.reverse([entry(state, merit) | state.history])
        plan = Plan.build(state.ctx.problem, state.ev, history)

        {:ok,
         %{
           plan: plan,
           burns: state.ev.scenario.maneuvers,
           history: history,
           metrics: %{
             wall_us: System.monotonic_time(:microsecond) - state.start,
             propagation_us: state.propagation_us,
             evaluations: evaluations
           }
         }}

      refusal ->
        failure(reason(state, refusal), [entry(state, merit) | state.history])
    end
  end

  defp evaluate(state, pending, point) do
    # A clipped value retains the original bound term in the plan and its digest.
    x =
      Enum.zip_with(point, state.ctx.problem.controls, fn
        :lower, c -> c.lower
        :upper, c -> c.upper
        value, _ -> value
      end)

    {state, trial, data} =
      case Problem.evaluate(state.ctx, x) do
        {:ok, ev} ->
          {%{state | propagation_us: state.propagation_us + ev.propagation_us}, {x, ev}, rows(ev)}

        {:error, reason} ->
          {%{state | last: reason}, nil, nil}
      end

    reportable = state.last not in [nil, false]

    step =
      if state.small,
        do: Native.supply_small(pending, data, reportable),
        else: Native.supply(pending, data, reportable)

    drive(step, state, trial)
  end

  defp entry(state, merit) do
    %{
      controls: state.x,
      residuals: Enum.map(state.ev.rows, & &1.residual),
      merit: merit,
      step_norm: 0.0,
      alpha: 0.0,
      rank: nil,
      pivot_ratio: nil,
      active_bounds: []
    }
  end

  defp keys(state, indices) do
    for i <- indices, c = Enum.at(state.ctx.problem.controls, i), do: [c.burn_id, c.parameter]
  end

  defp reason(state, {:rank_deficient, rank, indices}),
    do: {:rank_deficient, rank, keys(state, indices)}

  defp reason(state, {:bound_stall, indices}), do: {:bound_stall, keys(state, indices)}
  defp reason(state, :infeasible_trial), do: {:infeasible_trial, state.last}
  defp reason(_, reason), do: reason

  defp failure(reason, history), do: {:error, %{reason: reason, history: Enum.reverse(history)}}
end
