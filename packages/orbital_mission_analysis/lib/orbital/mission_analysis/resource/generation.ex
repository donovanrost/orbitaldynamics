defmodule Orbital.MissionAnalysis.Resource.Generation do
  @moduledoc """
  Replaceable bus-power source for the battery model. Prepared sessions are opaque
  and shared by all timeline replays. evaluate/2 receives Resource.Model's sampled
  input, including spacecraft state, full pointing, mode, scope and phase. Watts
  are nonnegative electrical power available at the bus, before battery charging
  losses. boundaries/1 declares known time discontinuities; sampled geometry can
  still contain unobserved crossings between epochs. Optional search_boundaries/2
  accepts the runtime state source for bounded geometric contact searches. Its
  evaluation budget is separate from resource midpoint stepping. Unknown is not
  zero power. Direct battery-bus generation supplies per-channel I–V curves
  instead of a power value. The battery resolves them at its terminal voltage.
  """
  @doc "Stable artifact identifier of this resource generation model (lower_snake, dotted); never a module name."
  @callback id() :: String.t()
  @callback prepare(Orbital.MissionAnalysis.Asset.t() | nil, term(), map()) ::
              {:ok, term(), map()} | {:error, term()}
  @callback boundaries(term()) :: [number()]
  @callback search_boundaries(term(), Orbital.Events.EventSearch.Source.t()) ::
              {:ok, [number()], term()} | {:unknown, term()} | {:error, term()}
  @optional_callbacks search_boundaries: 2
  @type source :: number() | {:battery_bus, [{map(), [map()]}]}
  @callback evaluate(map(), term()) ::
              {:ok, source(), map()} | {:unknown, term()} | {:error, term()}
end
