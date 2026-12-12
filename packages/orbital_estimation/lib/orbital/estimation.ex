defmodule Orbital.Estimation do
  @moduledoc """
  Batch orbit determination using Cartesian state and variational dynamics.
  See the package README for observation, covariance and convergence conventions.
  """
  alias Orbital.Estimation.{Linearization, Problem, Result}
  alias Orbital.Foundation.Matrix
  alias Orbital.Foundation.SquareRoot
  alias Orbital.Astro.Scenario
  def estimate(scenario, forces, measurements, opts \\ [])

  def estimate(%Scenario{} = s, forces, measurements, opts)
      when is_list(measurements) and is_list(forces) do
    with {:ok, p} <- Problem.prepare(s, forces, measurements, opts),
         do: iterate(p, p.x, 0, [], nil, 0, nil)
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  end

  def estimate(_, _, _, _), do: {:error, :invalid_estimation_problem}

  defp iterate(p, x, updates, history, previous, increases, initial) do
    with {:ok, fit} <- Linearization.run(p, x, updates),
         {solve_us, {:ok, step, norm, upper}} <-
           Linearization.timed(p.profile, fn -> SquareRoot.solution(fit.factor) end) do
      initial =
        initial || %{residuals: Enum.map(fit.records, & &1.raw), forces: fit.force_descriptions}

      stable = previous != nil and previous == fit.accepted

      increases =
        if stable and hd(history).normalized_correction >= 1 and
             fit.cost > hd(history).cost * (1 + 1.0e-12), do: increases + 1, else: 0

      entry = Map.merge(fit.summary, %{cost: fit.cost, normalized_correction: norm})
      entry = if p.profile, do: Map.put(entry, :solution_us, solve_us), else: entry
      history = [entry | history]
      converged = stable and norm < p.tolerance and (not p.editing or updates >= p.warmup)

      cond do
        increases >= p.divergence_limit ->
          {:error, {:diverged, Enum.reverse(history)}}

        converged or updates >= p.max_iterations ->
          started = System.monotonic_time(:microsecond)
          covariance = SquareRoot.covariance(upper, p.scales)

          mapped =
            Map.new(p.output_epochs, fn e ->
              {e, Result.map_covariance(covariance, Map.fetch!(fit.matrices, e))}
            end)

          statistics = Result.statistics(fit.records)

          history =
            if p.profile,
              do: [
                Map.update!(
                  entry,
                  :solution_us,
                  &(&1 + System.monotonic_time(:microsecond) - started)
                )
                | tl(history)
              ],
              else: history

          {:ok,
           %Result{
             initial_residuals: initial.residuals,
             reporting_states: fit.reporting_states,
             configuration: Problem.configuration(p, initial.forces),
             state: fit.scenario.initial_state,
             parameters: fit.parameters,
             parameter_order: p.ids,
             covariance: covariance,
             correlation: Matrix.correlation(covariance),
             mapped_covariances: mapped,
             residuals: fit.records,
             statistics: statistics,
             history: Enum.reverse(history),
             evaluations: updates + 1,
             updates: updates,
             termination: if(converged, do: :converged, else: :max_iterations)
           }}

        true ->
          iterate(
            p,
            Matrix.plus(x, Matrix.times(step, p.scales)),
            updates + 1,
            history,
            fit.accepted,
            increases,
            initial
          )
      end
    else
      {_, {:error, _} = error} -> error
      error -> error
    end
  end
end
