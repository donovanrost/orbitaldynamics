defmodule Orbital.Replanning.CampaignStrategySpec.ContentIdentity do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :algorithm, :string,
    required: true,
    const: "orbital.term.v1"

  field :sha256, :string, required: true, pattern: Orbital.Artifact.Patterns.sha256()
end
