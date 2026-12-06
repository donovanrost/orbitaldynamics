defmodule Orbital.Activity.ThermalPointing do
  @moduledoc """
  Thermal and pointing facet: pointing and attitude, thermal state and eclipse and lighting conditions.

  Fields and validation are declared in `Orbital.Activity.Facets`.
  """

  defstruct Orbital.Activity.Facets.defaults(:thermal_pointing)

  @type t :: %__MODULE__{}
end
