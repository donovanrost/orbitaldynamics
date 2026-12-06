defmodule OrbitalDynamics.Benchmark.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of the benchmark modules: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`. orbital_bench is dev/test only, so these contracts are available
  wherever the package is loaded (the capability catalogue reports the benchmark reporting
  capability only then).
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [OrbitalDynamics.Benchmark.Study.ReportSpec]
  end
end
