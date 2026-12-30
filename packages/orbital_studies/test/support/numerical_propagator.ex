defmodule Orbital.Studies.TestSupport.NumericalPropagator do
  @moduledoc false
  @behaviour Orbital.Astro.Propagator

  @impl true
  def id, do: "test.numerical"

  @impl true
  def capabilities, do: %{}

  @impl true
  def propagate(scenario, opts) do
    Orbital.Astro.Propagators.Numerical.propagate(scenario, opts[:forces], opts[:integrator])
  end
end
