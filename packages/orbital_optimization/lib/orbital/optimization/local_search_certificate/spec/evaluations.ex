defmodule Orbital.Optimization.LocalSearchCertificate.Spec.Evaluations do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :alternative_id, :stable_id, required: true
  field :generation_index, :integer, required: true, min: 0

  field :source_evidence_identity, :object, required: true, closed: true do
    field :algorithm, :string, required: true, const: "canonical_json_sha256.v1"
    field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
  end

  field :score_terms, :json_term,
    required: true,
    schema: %{
      "additionalProperties" => %{"type" => "number"},
      "minProperties" => 1,
      "propertyNames" => %{"pattern" => "^[A-Za-z][A-Za-z0-9_.-]*(?![\\s\\S])"},
      "type" => "object"
    }

  field :score, :number, required: true
  field :eligible, :boolean, required: true
  field :rejection_reasons, list_of(:string), required: true
  field :incumbent_after_evaluation_id, :stable_id, required: true, nullable: true
  field :rank, :integer, required: true, min: 1, nullable: true
end
