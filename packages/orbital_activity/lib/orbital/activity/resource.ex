defmodule Orbital.Activity.Resource do
  @moduledoc """
  Resource facet: resource identity and trust, margins, battery state, availability flags and activity-type suppression.

  Fields and validation are declared in `Orbital.Activity.Facets`.
  """

  defstruct Orbital.Activity.Facets.defaults(:resource)

  @type t :: %__MODULE__{}
end
