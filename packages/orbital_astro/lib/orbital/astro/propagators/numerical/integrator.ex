defmodule Orbital.Astro.Propagators.Numerical.Integrator do
  @moduledoc """
  Advances a Cartesian state over an interval. The stage clock is absolute
  seconds since J2000. The interval length is supplied separately to retain
  precision at large absolute epochs. The controller state is opaque to the
  sampling loop and is retained at each completed output boundary.
  """
  alias Orbital.Foundation.Vector3
  @type state :: {number(), Vector3.t(), Vector3.t()}
  @type dynamics :: (number(), Vector3.t(), Vector3.t() -> Vector3.t() | {:error, term()})
  @callback prepare(term()) :: {:ok, term()} | {:error, term()}
  @callback advance(dynamics(), term(), state(), number()) ::
              {:ok, state(), term()} | {:error, term()}
end
