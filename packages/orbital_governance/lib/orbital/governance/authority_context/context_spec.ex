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
    pattern: "^authority_context:[0-9a-f]{64}$"
  )

  field(:authority_source, :string, required: true, min: 1)
  field(:source_revision, :string, required: true, min: 1)

  field(:effective_from, :string,
    required: true,
    pattern: "Z$",
    schema: %{"format" => "date-time"}
  )

  field(:valid_until, :string, required: true, pattern: "Z$", schema: %{"format" => "date-time"})

  field(:evaluation_time, :string,
    required: true,
    pattern: "Z$",
    schema: %{"format" => "date-time"}
  )

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: Orbital.Governance.AuthorityContext.ContextSpec.Checks.validate([], path, artifact)
end
