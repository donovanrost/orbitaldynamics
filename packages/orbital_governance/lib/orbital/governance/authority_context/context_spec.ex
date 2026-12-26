defmodule Orbital.Governance.AuthorityContext.ContextSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "authority_context.v1",
    family: "authority_context",
    version: 1,
    nested_contracts: []

  schema_contract_field()

  field(:authority_context_id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("authority_context:")
  )

  field(:authority_source, :string, required: true, min: 1)
  field(:source_revision, :string, required: true, min: 1)

  field(:effective_from, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}
  )

  field(:valid_until, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}
  )

  field(:evaluation_time, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}
  )

  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.
  def semantic_checks(artifact, path),
    do: Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate([], path, artifact)
end
