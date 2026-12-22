defmodule Orbital.OrbitData.Catalog.Entry do
  @moduledoc "An orbit at its source epoch with independent object and uncertainty bindings."
  @enforce_keys [:id, :aliases, :orbit, :covariance, :tai_epoch, :format, :member, :record]
  defstruct @enforce_keys

  def epoch(%__MODULE__{orbit: {_, orbit}}), do: orbit.epoch
end
