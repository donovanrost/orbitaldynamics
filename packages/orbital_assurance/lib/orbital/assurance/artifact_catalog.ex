defmodule Orbital.Assurance.ArtifactCatalog do
  @moduledoc """
  Artifact catalogue of orbital_assurance: the contract modules this package owns.

  Registered under `:artifact_catalogs` in the package's `mix.exs`; see
  `Orbital.Artifact.Catalog`.
  """

  @behaviour Orbital.Artifact.Catalog

  @impl true
  def contract_modules do
    [
      Orbital.Assurance.ModelValidation.RecordSpec,
      Orbital.Assurance.ModelValidation.TolerancePolicySpec,
      Orbital.Assurance.Validation.ModelAcceptanceReportSpec,
      Orbital.Assurance.Validation.ReferenceCheckSpec,
      Orbital.Assurance.Validation.ReferenceFixtureReportSpec,
      Orbital.Assurance.Validation.ReferenceReportSpec,
      Orbital.Assurance.Validation.SafetyCaseSummarySpec,
      Orbital.Assurance.Validation.SchemaMigrationReportSpec,
      Orbital.Assurance.Validation.SchemaValidationBatchReportSpec,
      Orbital.Assurance.Validation.SchemaValidationReportSpec
    ]
  end
end
