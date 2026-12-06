defmodule OrbitalDynamics.SpecCatalog do
  @moduledoc """
  Artifact catalogue of the orbital_dynamics harness layer: specs declared beside their producers
  in the validation, benchmark and schema-export code (C5a). Registered under `:artifact_catalogs`
  in `mix.exs`. It also supplies the workspace-wide `infer/2`, which recognises wrapped artifacts
  (see `OrbitalDynamics.Contracts.Inference`) against the aggregate over every package.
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

  @impl true
  def infer(artifact, opts) when is_map(artifact),
    do:
      OrbitalDynamics.Contracts.Inference.resolve(
        artifact,
        opts,
        Orbital.Artifact.Catalog.contracts()
      )

  def infer(_artifact, _opts), do: :pass
end
