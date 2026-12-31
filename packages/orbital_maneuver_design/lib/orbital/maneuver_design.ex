defmodule Orbital.ManeuverDesign do
  @moduledoc "Local equality targeting for scheduled spacecraft maneuvers."
  alias Orbital.ManeuverDesign.{Linear, Plan, Problem}
  alias Orbital.Foundation.Matrix

  @doc "Corrects burn controls until every goal is inside its own tolerance."
  def solve(%Problem{} = p, opts \\ []) do
    start = System.monotonic_time(:microsecond)
    limit = Keyword.get(opts, :max_iterations, 16)

    with true <- is_integer(limit) and limit >= 0,
         {:ok, ctx, x} <- Problem.prepare(p),
         {:ok, ev} <- evaluate(ctx, x) do
      iterate(ctx, x, ev, limit, [], %{
        start: start,
        propagation_us: ev.propagation_us,
        evaluations: 1
      })
    else
      false -> failure(:invalid_iteration_limit, [])
      {:error, reason} -> failure(reason, [])
    end
  end

  defp evaluate(ctx, x) do
    with {:ok, ev} <- Problem.evaluate(ctx, x) do
      {r, j} =
        Enum.zip_with(ev.rows, ctx.problem.goals, fn row, goal ->
          jacobian =
            Enum.zip_with(row.gradient, ctx.problem.controls, &(&1 * &2.scale / goal.tolerance))

          {row.residual / goal.tolerance, jacobian}
        end)
        |> Enum.unzip()

      {:ok, Map.merge(ev, %{r: r, j: j, merit: Matrix.dot(r, r) / 2})}
    end
  end

  defp iterate(ctx, x, ev, remaining, history, stats) do
    entry = %{
      controls: x,
      residuals: Enum.map(ev.rows, & &1.residual),
      merit: ev.merit,
      step_norm: 0.0,
      alpha: 0.0,
      rank: nil,
      pivot_ratio: nil,
      active_bounds: []
    }

    cond do
      Enum.all?(ev.r, &(abs(&1) <= 1)) ->
        history = Enum.reverse([entry | history])
        plan = Plan.build(ctx.problem, ev, history)

        {:ok,
         %{
           plan: plan,
           burns: ev.scenario.maneuvers,
           history: history,
           metrics: %{
             wall_us: System.monotonic_time(:microsecond) - stats.start,
             propagation_us: stats.propagation_us,
             evaluations: stats.evaluations
           }
         }}

      remaining == 0 ->
        failure(:max_iterations, [entry | history])

      true ->
        controls = ctx.problem.controls

        case correction(ev, x, controls, Enum.to_list(0..(length(x) - 1)), []) do
          {:ok, step, rank, ratio, active} ->
            step =
              Enum.zip_with(step, controls, fn s, c ->
                max(-c.max_step, min(c.max_step, s * c.scale))
              end)

            case trial(ctx, x, step, ev.merit, 1.0, stats, nil) do
              {:ok, next, next_ev, alpha, stats} ->
                delta =
                  Enum.zip_with([next, x, controls], fn [new, old, c] -> (new - old) / c.scale end)

                norm = :math.sqrt(Matrix.dot(delta, delta))

                row = %{
                  entry
                  | alpha: alpha,
                    step_norm: norm,
                    rank: rank,
                    pivot_ratio: ratio,
                    active_bounds: active
                }

                iterate(ctx, next, next_ev, remaining - 1, [row | history], stats)

              {:error, :line_search_stalled} when active != [] ->
                failure({:bound_stall, active}, [entry | history])

              {:error, reason} ->
                failure(reason, [entry | history])
            end

          {:error, reason} ->
            failure(reason, [entry | history])
        end
    end
  end

  defp correction(_, _, _, [], active), do: {:error, {:bound_stall, active}}

  defp correction(ev, x, controls, free, active) do
    a = Enum.map(ev.j, fn row -> Enum.map(free, &Enum.at(row, &1)) end)

    case Linear.step(a, Enum.map(ev.r, &(-&1))) do
      {:ok, d, rank, ratio} ->
        pairs = Enum.zip(free, d)

        outward =
          for {i, s} <- pairs,
              c = Enum.at(controls, i),
              y = Enum.at(x, i),
              (y <= c.lower and s < 0) or (y >= c.upper and s > 0),
              do: i

        if outward == [] do
          sol = Map.new(pairs)
          {:ok, Enum.with_index(x, fn _, i -> Map.get(sol, i, 0.0) end), rank, ratio, active}
        else
          correction(
            ev,
            x,
            controls,
            free -- outward,
            active ++ Enum.map(outward, &key(controls, &1))
          )
        end

      {:error, _, _} when active != [] ->
        {:error, {:bound_stall, active}}

      {:error, rank, dependent} ->
        indices = if dependent == :rows, do: free, else: Enum.map(dependent, &Enum.at(free, &1))
        {:error, {:rank_deficient, rank, Enum.map(indices, &key(controls, &1))}}
    end
  end

  defp key(controls, i) do
    c = Enum.at(controls, i)
    [c.burn_id, c.parameter]
  end

  defp trial(_, _, _, _, alpha, _, last) when alpha < 1.0e-6,
    do: {:error, if(last, do: {:infeasible_trial, last}, else: :line_search_stalled)}

  defp trial(ctx, x, d, merit, alpha, stats, last) do
    next =
      Enum.zip_with([x, d, ctx.problem.controls], fn [y, s, c] ->
        max(c.lower, min(c.upper, y + alpha * s))
      end)

    case evaluate(ctx, next) do
      {:ok, ev} ->
        stats = %{
          stats
          | evaluations: stats.evaluations + 1,
            propagation_us: stats.propagation_us + ev.propagation_us
        }

        if ev.merit < merit,
          do: {:ok, next, ev, alpha, stats},
          else: trial(ctx, x, d, merit, alpha / 2, stats, last)

      {:error, reason} ->
        trial(ctx, x, d, merit, alpha / 2, stats, reason)
    end
  end

  defp failure(reason, history), do: {:error, %{reason: reason, history: Enum.reverse(history)}}
end
