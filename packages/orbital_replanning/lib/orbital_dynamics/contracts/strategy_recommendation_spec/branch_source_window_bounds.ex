defmodule OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.BranchSourceWindowBounds do
  @moduledoc false

  use Orbital.Artifact.Spec,
    fragment: true,
    closed: true,
    schema_keywords: [
      {"anyOf",
       [%{"required" => ["earliest_starts_at_s"]}, %{"required" => ["latest_ends_at_s"]}]}
    ]

  field :source_window_id, :stable_id, required: true
  field :earliest_starts_at_s, :number
  field :latest_ends_at_s, :number
end
