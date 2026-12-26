defmodule Orbital.Foundation.TDBModel do
  @moduledoc """
  A prepared geocentric time model. The input scale identifies the independent
  coordinate. Return the correction in seconds to add to that coordinate to
  reach the other scale. An Epoch input preserves exact coverage boundaries.
  """
  @callback tdb_model_id(struct()) :: String.t() | nil
  @callback tdb_source(struct()) :: map()
  @callback offset(struct(), :tt | :tdb, number() | Orbital.Foundation.Epoch.t()) ::
              float() | {:error, term()}
end
