defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceTimelineProtection do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :changed_executed_activity_ids, list_of(:stable_id)
  field :changed_executed_count, :integer, min: 0
  field :changed_locked_or_approved_activity_ids, list_of(:stable_id)
  field :changed_locked_or_approved_count, :integer, min: 0
  field :preserved_executed_activity_ids, list_of(:stable_id)
  field :preserved_executed_count, :integer, min: 0
  field :preserved_locked_or_approved_activity_ids, list_of(:stable_id)
  field :preserved_locked_or_approved_count, :integer, min: 0
end
