defmodule OrbitalDynamics.Activity.Contact do
  @moduledoc """
  Ground-station contact facet: station calendar and reservation state, station capacity and the command window.

  Fields and validation are declared in `OrbitalDynamics.Activity.Facets`.
  """

  defstruct OrbitalDynamics.Activity.Facets.defaults(:contact)

  @type t :: %__MODULE__{}
end
