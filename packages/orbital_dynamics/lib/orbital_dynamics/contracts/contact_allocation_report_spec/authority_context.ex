defmodule OrbitalDynamics.Contracts.ContactAllocationReportSpec.AuthorityContext do
  @moduledoc false

  use OrbitalDynamics.Artifact.Spec, fragment: true, closed: true

  field :schema_contract, :string, required: true, const: "authority_context.v1"

  field :authority_context_id, :string,
    required: true,
    pattern: "^authority_context:[0-9a-f]{64}$"

  field :authority_source, :string, required: true, min: 1
  field :source_revision, :string, required: true, min: 1

  field :effective_from, :string,
    required: true,
    pattern: "Z$",
    schema: %{"format" => "date-time"}

  field :valid_until, :string, required: true, pattern: "Z$", schema: %{"format" => "date-time"}

  field :evaluation_time, :string,
    required: true,
    pattern: "Z$",
    schema: %{"format" => "date-time"}
end
