defmodule Orbital.Optimization.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_optimization: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Optimization.LocalSearchCertificate.Spec,
      Orbital.Optimization.ParetoFrontierReportSpec,
      Orbital.Optimization.RankingComparisonReportSpec
    ]
  end
end
