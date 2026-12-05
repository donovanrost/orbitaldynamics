defmodule OrbitalDynamics.Contracts.RegistryCatalog do
  @moduledoc """
  Every executable artifact contract of the running system.

  A thin facade over `OrbitalDynamics.Artifact.Catalog`: the union of the
  catalogues each package registers (including this package's
  `OrbitalDynamics.Contracts.CentralCatalog`). Used by schema export, lint and
  capability reporting.
  """

  alias OrbitalDynamics.Artifact.Catalog

  @doc "Every registered contract module."
  def modules, do: Catalog.modules()

  @doc "Every contract specification by name."
  def contracts, do: Catalog.contracts()

  @doc "`{:ok, module, spec}` or `:error`."
  def fetch(name), do: Catalog.fetch(name)
end
