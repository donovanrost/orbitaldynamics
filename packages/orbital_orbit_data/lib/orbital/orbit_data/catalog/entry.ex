defmodule Orbital.OrbitData.Catalog.Entry do
  @moduledoc "An orbit at its source epoch with independent object and uncertainty bindings."
  @enforce_keys [:id, :aliases, :orbit, :covariance, :epoch, :tai_s, :format, :member, :record]
  defstruct @enforce_keys
end
