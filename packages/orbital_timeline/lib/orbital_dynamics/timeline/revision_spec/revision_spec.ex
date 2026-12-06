defmodule OrbitalDynamics.Timeline.RevisionSpec do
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
    pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
    schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
  )

  field(:transition_batch_id, :string,
    required: true,
    pattern: "^(?:timeline_transition_batch\\.sha256:)[0-9a-f]{64}$",
    schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
  )

  field(:replacement_revision_id, :string,
    required: true,
    pattern: "^(?:timeline_revision\\.sha256:)[0-9a-f]{64}$",
    schema: %{"x-stable-id-pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"}
  )

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Timeline.RevisionSpec.Checks.validate([], path, artifact)
end
