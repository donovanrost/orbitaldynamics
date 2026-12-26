defmodule Orbital.Optimization.LocalSearchCertificate.Spec.Entries do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :alternative_id, :stable_id, required: true
  field :source_id, :stable_id, required: true
  field :source_revision, :stable_id, required: true

  field :content_identity, :object, required: true, closed: true do
    field :algorithm, :string, required: true, const: "canonical_json_sha256.v1"
    field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
  end
end
