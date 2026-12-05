defmodule OrbitalDynamics.Contracts.CampaignPlanSpec.PlanningHorizon do
  @moduledoc false

  use OrbitalDynamics.Artifact.Spec,
    fragment: true,
    schema_keywords: [{"dependentRequired", %{"output_step_s" => ["duration_s"]}}]

  field :duration_s, :number, schema: %{"exclusiveMinimum" => 0.0}
  field :output_step_s, :number, schema: %{"exclusiveMinimum" => 0.0}
end
