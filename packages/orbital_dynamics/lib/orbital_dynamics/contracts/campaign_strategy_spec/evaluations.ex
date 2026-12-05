defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Evaluations do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :branch_id, :stable_id, required: true
  field :score, :number, required: true

  field :branch_score_term_identity, :object, required: true, closed: true do
    field :algorithm, :string,
      required: true,
      const: "erlang_term_to_binary_deterministic_sha256.v1"

    field :sha256, :string, required: true, pattern: "^[0-9a-f]{64}$"
  end

  field :status,
        enum(["eligible", "infeasible", "policy_blocked", "infeasible_and_policy_blocked"]),
        required: true

  field :eligible, :boolean, required: true

  field :hard_feasibility,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.HardFeasibility),
        required: true

  field :policy_blocker, :map, required: true, nullable: true
  field :blocker_reasons, list_of(:string), required: true
end
