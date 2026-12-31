defmodule OrbitalDynamics.BarrierPropagator do
  @moduledoc false

  alias Orbital.Astro.Propagators.TwoBody

  def id, do: "test.barrier"
  def capabilities, do: %{}

  def propagate(scenario, opts) do
    result = TwoBody.propagate(scenario, opts)

    if observer = :persistent_term.get(__MODULE__, nil) do
      send(observer, {:computed, scenario.id, self()})

      receive do
        :release -> :ok
      after
        10_000 -> raise "test did not release worker"
      end
    end

    result
  end
end
