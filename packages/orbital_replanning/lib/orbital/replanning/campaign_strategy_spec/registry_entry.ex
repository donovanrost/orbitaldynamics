defmodule Orbital.Replanning.CampaignStrategySpec.RegistryEntry do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true, closed: true

  field :parameter_revision, :stable_id, required: true

  field :parameter_content_identity,
        nested(Orbital.Replanning.CampaignStrategySpec.ContentIdentity), required: true

  field :resource_state_trace_id, :stable_id, required: true
  field :downlink_link_budget_id, :stable_id, required: true
end
