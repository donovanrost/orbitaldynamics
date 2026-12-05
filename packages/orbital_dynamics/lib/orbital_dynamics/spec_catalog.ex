defmodule OrbitalDynamics.SpecCatalog do
  @moduledoc """
  Artifact catalogue of the orbital_dynamics harness layer: specs declared beside their producers
  in the validation, benchmark and schema-export code (C5a). Registered under `:artifact_catalogs`
  in `mix.exs` next to `OrbitalDynamics.Contracts.CentralCatalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      OrbitalDynamics.Benchmark.Study.ReportSpec,
      OrbitalDynamics.Schema.StudyManifest.FieldReferenceSpec,
      OrbitalDynamics.Schema.ValidationBatchReportSpec,
      OrbitalDynamics.Schema.ValidationReportSpec,
      OrbitalDynamics.Validation.CapabilityCatalogSpec,
      OrbitalDynamics.Validation.ReferenceCheckSpec,
      OrbitalDynamics.Validation.ReferenceFixtureReportSpec,
      OrbitalDynamics.Validation.ReferenceReportSpec,
      OrbitalDynamics.Validation.SchemaMigrationReportSpec
    ]
  end
end
