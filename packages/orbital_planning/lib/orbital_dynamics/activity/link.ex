defmodule OrbitalDynamics.Activity.Link do
  @moduledoc """
  Link and data facet: data volumes, delivery timing and latency, throughput, link configuration, rates and link quality.

  Fields and validation are declared in `OrbitalDynamics.Activity.Facets`.
  """

  defstruct OrbitalDynamics.Activity.Facets.defaults(:link)

  @type t :: %__MODULE__{}
end
