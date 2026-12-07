defmodule OrbitalDynamics.SpecCatalog do
  @moduledoc """
  Artifact catalogue of the orbital_dynamics harness layer: specs declared beside their producers
  in the validation, benchmark and schema-export code (C5a). Registered under `:artifact_catalogs`
  in `mix.exs`. Inference of wrapped artifacts lives in the catalogue of the package that owns the
  wrapper (`infer/2` of each `ArtifactCatalog`).
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.Schema.ValidationBatchReportSpec,
      OrbitalDynamics.Schema.ValidationReportSpec,
      OrbitalDynamics.CapabilityCatalogSpec,
      OrbitalDynamics.Schema.MigrationReportSpec
    ]
  end
end
