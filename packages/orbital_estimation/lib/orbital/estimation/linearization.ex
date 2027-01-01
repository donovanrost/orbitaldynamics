defmodule Orbital.Estimation.Linearization do
  @moduledoc false
  alias Orbital.Estimation.{Fit, Problem}
  alias Orbital.Astro.Propagators.Numerical

  def run(p, x, updates, previous) do
    {s, params} = Problem.scenario(p, x)
    {prop_us, arc} = timed(p.profile, fn -> propagate(p, s) end)

    with {:ok, states, stm, descriptions} <- arc,
         {us, {:ok, fit}} <-
           timed(p.profile, fn -> Fit.run(p, states, params, stm, x, updates, previous) end) do
      summary =
        if p.profile do
          Map.merge(fit.summary, %{
            propagation_us: prop_us,
            evaluation_us: us - fit.qr_us,
            qr_us: fit.qr_us,
            solution_us: 0
          })
        else
          fit.summary
        end

      {:ok,
       Map.merge(fit, %{
         scenario: s,
         parameters: params,
         reporting_states: Map.take(states, p.output_epochs),
         force_descriptions: descriptions,
         summary: summary
       })}
    else
      {_, {:error, _} = error} -> error
      error -> error
    end
  end

  defp timed(true, fun), do: :timer.tc(fun)
  defp timed(false, fun), do: {0, fun.()}

  defp propagate(%{offsets: []}, _), do: {:ok, %{}, [], []}

  defp propagate(p, s) do
    with {:ok, result} <-
           Numerical.propagate_variational_at(s, p.forces, p.integrator, p.offsets,
             parameters: p.force_parameters
           ) do
      samples = List.to_tuple(result.trajectory.states)
      states = Map.new(p.slots, fn {epoch, i} -> {epoch, %{elem(samples, i) | epoch: epoch}} end)
      {:ok, states, result.stm, result.trajectory.assumptions.forces}
    end
  end
end
