defmodule Orbital.ManeuverDesign.StationKeeping.Policy do
  @moduledoc """
  A predictive station-keeping policy. Local times start at the current forecast
  origin. A burn decision includes seconds until the design origin and the
  JSON-compatible measurements used to construct the targeting problem.
  """
  @callback prepare(map(), struct()) :: {:ok, map()} | {:error, term()}
  @callback forecast(struct(), map(), map()) ::
              {:coast, map()} | {:burn, number(), map()} | {:terminate, String.t(), map()}
  @callback design(struct(), map(), map(), String.t(), map()) ::
              {:ok, struct(), number(), atom()} | {:error, term()}
  @callback quantities(map()) :: [
              {String.t(), (struct() -> number()), {number(), number()} | nil}
            ]
end
