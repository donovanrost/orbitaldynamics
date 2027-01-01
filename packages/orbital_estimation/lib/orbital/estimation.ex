defmodule Orbital.Estimation do
  @moduledoc """
  Batch orbit determination using Cartesian state and variational dynamics.
  See the package README for observation, covariance and convergence conventions.
  """
  alias Orbital.Estimation.{Fit, Linearization, Problem, Result}
  alias Orbital.Astro.Scenario
  def estimate(scenario, forces, measurements, opts \\ [])

  def estimate(%Scenario{} = s, forces, measurements, opts)
      when is_list(measurements) and is_list(forces) do
    with {:ok, p} <- Problem.prepare(s, forces, measurements, opts),
         do: iterate(Fit.prepare(p), p.x, 0, [], nil, nil)
  rescue
    ArithmeticError -> {:error, :numerical_overflow}
  end

  def estimate(_, _, _, _), do: {:error, :invalid_estimation_problem}

  defp iterate(p, x, updates, history, previous, initial) do
    with {:ok, fit} <- Linearization.run(p, x, updates, previous) do
      initial =
        initial || %{residuals: Enum.map(fit.records, & &1.raw), forces: fit.force_descriptions}

      history = [fit.summary | history]

      case fit.decision do
        :diverged ->
          {:error, {:diverged, Enum.reverse(history)}}

        :next ->
          iterate(p, fit.next, updates + 1, history, fit.previous, initial)

        termination ->
          started = System.monotonic_time(:microsecond)
          {covariance, correlation, reports} = fit.uncertainty
          width = length(x)

          mapped =
            Map.new(Enum.zip(p.output_epochs, reports), fn {e, m} ->
              {e, Enum.chunk_every(m, width)}
            end)

          statistics = Result.statistics(fit.records)

          history =
            if p.profile do
              [
                %{fit.summary | solution_us: System.monotonic_time(:microsecond) - started}
                | tl(history)
              ]
            else
              history
            end

          {:ok,
           %Result{
             initial_residuals: initial.residuals,
             reporting_states: fit.reporting_states,
             configuration: Problem.configuration(p, initial.forces),
             state: fit.scenario.initial_state,
             parameters: fit.parameters,
             parameter_order: p.ids,
             covariance: Enum.chunk_every(covariance, width),
             correlation: Enum.chunk_every(correlation, width),
             mapped_covariances: mapped,
             residuals: fit.records,
             statistics: statistics,
             history: Enum.reverse(history),
             evaluations: updates + 1,
             updates: updates,
             termination: termination
           }}
      end
    end
  end
end
