defmodule Orbital.Studies.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_studies: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Studies.CheckpointSpec,
      Orbital.Studies.Manifest.LintReportSpec,
      OrbitalDynamics.Schema.StudyManifest.FieldReferenceSpec,
      Orbital.Studies.ResultArtifact.MonteCarloReproducibilityReportSpec,
      Orbital.Studies.ResultArtifact.Spec
    ]
  end
end
