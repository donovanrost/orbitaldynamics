defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.AuthorityContext do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :schema_contract, :string, required: true, const: "authority_context.v1"

  field :authority_context_id, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.sha256("authority_context:")

  field :authority_source, :string, required: true, min: 1
  field :source_revision, :string, required: true, min: 1

  field :effective_from, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}

  field :valid_until, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}

  field :evaluation_time, :string,
    required: true,
    pattern: Orbital.Artifact.Patterns.utc_suffix(),
    schema: %{"format" => "date-time"}
end
