defmodule Orbital.Replanning.CampaignStrategySpec.EvidenceBinding do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :id, :stable_id, required: true, nullable: true
  field :expected_id, :stable_id, required: true, nullable: true
  field :revision, :stable_id, nullable: true
end
