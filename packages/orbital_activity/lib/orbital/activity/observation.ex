defmodule Orbital.Activity.Observation do
  @moduledoc """
  Observation and feedback facet: collection and product identity, target priority and objectives, realized contact/command/observation/maneuver outcomes and image quality.

  Fields and validation are declared in `Orbital.Activity.FacetTable`.
  """

  defstruct Orbital.Activity.FacetTable.defaults(:observation)

  @type t :: %__MODULE__{}
end
