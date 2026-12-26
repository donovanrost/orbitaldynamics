defmodule Orbital.Replanning.CampaignStrategySpec.ContentIdentity do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :algorithm, :string,
    required: true,
    const: "erlang_term_to_binary_deterministic_sha256.v1"

  field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
end
