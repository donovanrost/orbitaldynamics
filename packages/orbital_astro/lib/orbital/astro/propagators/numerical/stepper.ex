defmodule Orbital.Astro.Propagators.Numerical.Stepper do
  @moduledoc """
  Dense integrator extension for the numerical propagator. Initialization extends
  the output cursor with the internal step state. Sampling advances to cover an
  elapsed offset and emits a state, retaining enough data for exact continuation.
  """
  alias Orbital.Astro.Scenario
  alias Orbital.Foundation.Vector3
  alias Orbital.Astro.Propagators.Numerical.Integrator

  @callback prepare(term()) :: {:ok, term()} | {:error, term()}
  @callback init(map(), Scenario.t()) :: map()
  @callback sample(map(), number(), Integrator.dynamics()) :: {:ok, map()} | {:error, term()}
  @callback interpolate(term(), number()) :: {Vector3.t(), Vector3.t()}
  @callback interpolate_state(term(), number()) :: {Vector3.t(), Vector3.t()}
  @callback validate_fleet(term()) :: :ok | {:error, term()}
  @optional_callbacks validate_fleet: 1, interpolate_state: 2

  @doc false
  def implemented?(module) do
    function_exported?(module, :sample, 3) and function_exported?(module, :init, 2) and
      function_exported?(module, :interpolate, 2)
  end
end
