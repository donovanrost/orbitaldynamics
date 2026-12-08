defmodule OrbitalDynamics.Schema do
  @moduledoc """
  Public schema API over the artifact catalogue.

  Every executable contract is a spec registered in a package catalogue
  (`Orbital.Artifact.Catalog`). This module aggregates them: derived JSON Schema export
  and bundle, file lint, `validate_artifact/2`, and capability reporting.
  """

  @schema_validation_report "schema_validation_report.v1"
  @schema_validation_batch_report "schema_validation_batch_report.v1"
  @schema_migration_report "schema_migration_report.v1"

  @json_schema_draft "https://json-schema.org/draft/2020-12/schema"
  @stable_id_pattern Orbital.Artifact.StableIdValidation.pattern()

  @doc """
  Returns the known executable artifact contracts.
  """
  def contracts, do: Orbital.Artifact.Catalog.contracts()

  @doc """
  Returns public capability metadata for the executable artifact registry.
  """
  def capabilities do
    Orbital.Artifact.ContractRegistryCapability.build(
      contracts(),
      json_schema_draft: @json_schema_draft,
      compatibility_policy: compatibility_policy(),
      identity_policy: identity_policy(),
      validation_report_contracts: [
        @schema_validation_report,
        @schema_validation_batch_report,
        @schema_migration_report
      ]
    )
  end

  @doc """
  Returns the schema export compatibility policy.

  The current JSON Schema documents are top-level compatibility exports. Nested
  and semantic checks remain in the executable Elixir validators, so published
  contract compatibility is evaluated against required fields, their coarse
  exported types, and schema contract/version identifiers.
  """
  def compatibility_policy, do: Orbital.Artifact.ExportPolicy.compatibility_policy()

  @doc """
  Returns the stable identity policy for public artifact IDs.
  """
  def identity_policy,
    do:
      Orbital.Artifact.ExportPolicy.identity_policy(
        @stable_id_pattern,
        Orbital.Artifact.ExportPolicy.generated_id_scopes()
      )

  @doc """
  Returns one known contract by name.
  """
  def contract(name) when is_binary(name),
    do: Map.fetch(contracts(), name)

  @doc """
  Exports one executable contract as a machine-readable JSON Schema document.

  The generated schema is intentionally a top-level compatibility contract. The
  Elixir validators remain the source of truth for nested rows and semantic
  checks while artifact shapes are still maturing.
  """
  def json_schema(name) when is_binary(name) do
    with {:ok, %{"spec_module" => module}} <- contract(name) do
      {:ok,
       Orbital.Artifact.Spec.JsonSchema.document(module.__spec__(),
         json_schema_draft: @json_schema_draft,
         id_base: "https://orbital-dynamics.local/schemas/",
         title_prefix: "OrbitalDynamics ",
         compatibility_policy: compatibility_policy(),
         identity_policy: identity_policy()
       )}
    end
  end

  @doc """
  Exports all executable contracts as a deterministic registry bundle.
  """
  def json_schema_bundle do
    Orbital.Artifact.JsonExport.bundle(
      contracts(),
      [
        json_schema_draft: @json_schema_draft,
        compatibility_policy: compatibility_policy(),
        identity_policy: identity_policy(),
        bundle_id:
          "https://orbital-dynamics.local/schemas/orbital_dynamics.schema_bundle.v1.json",
        bundle_title: "OrbitalDynamics Artifact Schema Bundle",
        bundle_contract: "orbital_dynamics.schema_bundle.v1"
      ],
      &json_schema/1
    )
  end

  @doc """
  Writes one exported JSON Schema document to disk.
  """
  def write_json_schema!(name, path) when is_binary(name) and is_binary(path) do
    Orbital.Artifact.JsonExport.write_schema!(name, path, &json_schema/1)
  end

  @doc """
  Writes the exported JSON Schema registry bundle to disk.
  """
  def write_json_schema_bundle!(path) when is_binary(path) do
    Orbital.Artifact.JsonExport.write_bundle!(json_schema_bundle(), path)
  end

  @doc """
  Writes every exported contract schema to a directory.
  """
  def write_json_schema_files!(directory) when is_binary(directory) do
    Orbital.Artifact.JsonExport.write_files!(
      contracts(),
      directory,
      &json_schema/1
    )
  end

  @doc """
  Declares the model limits for schema validation reports.
  """
  def schema_validation_model_limits,
    do: Orbital.Artifact.ContractRegistryCapability.model_limits()

  @doc """
  Validates an artifact map against the inferred or requested contract.

  Returns `{:ok, report}` when the artifact satisfies the contract and
  `{:error, report}` otherwise. Reports are JSON-serializable maps.
  """
  def validate_artifact(artifact, opts \\ []) do
    Orbital.Artifact.Catalog.validate(artifact, opts)
  end

  @doc """
  Wraps artifact validation in a `schema_validation_report.v1` artifact.
  """
  def validation_report(artifact, opts \\ []) do
    Orbital.Assurance.Validation.SchemaReport.validation_report_for_artifact(
      artifact,
      opts,
      &validate_artifact/2,
      schema_contract: @schema_validation_report,
      model_limits: schema_validation_model_limits()
    )
  end

  @doc """
  Validates a JSON artifact file.

  If the file is a study result artifact with an embedded `campaign_plan`, the
  nested campaign artifact is validated by default.
  """
  def lint_file(path, opts \\ []) when is_binary(path) do
    Orbital.Artifact.FileLint.lint_file(path, opts, &validate_artifact/2)
  end

  @doc """
  Validates a JSON artifact file and returns `schema_validation_report.v1`.
  """
  def lint_file_report(path, opts \\ []) when is_binary(path) do
    Orbital.Artifact.FileLint.lint_file_report(path, opts, &validation_report/2)
  end
end
