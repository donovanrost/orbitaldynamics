defmodule Orbital.Timeline.RevisionSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "timeline_revision.v1",
    family: "timeline_revision",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field(:identity_scheme, :string, required: true, const: "sha256_canonical_json")
  field(:canonicalization, :string, required: true, const: "timeline_revision_content.v1")

  field(:prior_revision_id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
    schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
  )

  field(:transition_batch_id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("timeline_transition_batch.sha256:"),
    schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
  )

  field(:replacement_revision_id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("timeline_revision.sha256:"),
    schema: %{"x-stable-id-pattern" => Orbital.Artifact.StableIdValidation.pattern()}
  )

  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.
  def semantic_checks(artifact, path),
    do: Orbital.Timeline.RevisionSpec.Checks.validate([], path, artifact)
end
