defmodule Orbital.Activity.Contact do
  @moduledoc """
  Ground-station contact facet: station calendar and reservation state, station capacity and the command window.

  Fields and validation are declared in `Orbital.Activity.FacetTable`.
  """

  defstruct Orbital.Activity.FacetTable.defaults(:contact)

  @type t :: %__MODULE__{}
end
