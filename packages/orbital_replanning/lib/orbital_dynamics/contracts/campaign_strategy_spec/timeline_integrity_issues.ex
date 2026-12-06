defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.TimelineIntegrityIssues do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :type,
        enum([
          "dependency_cycle",
          "dependency_order_violation",
          "duplicate_dependency_activity",
          "duplicate_dependency_timeline",
          "duplicate_exclusivity_activity",
          "duplicate_exclusivity_timeline",
          "exclusivity_group_overlap",
          "exclusivity_overlap",
          "invalid_activity_input",
          "missing_dependency_activity",
          "missing_dependency_timeline",
          "self_dependency_activity",
          "self_dependency_timeline"
        ]),
        required: true

  field :dependency_activity_id, :stable_id
  field :dependency_order_violation_activity_id, :stable_id
  field :dependency_order_violation_timeline_id, :stable_id
  field :dependency_timeline_id, :stable_id
  field :duplicate_dependency_activity_id, :stable_id
  field :duplicate_dependency_timeline_id, :stable_id
  field :duplicate_exclusivity_activity_id, :stable_id
  field :duplicate_exclusivity_timeline_id, :stable_id
  field :exclusivity_violation_activity_id, :stable_id
  field :exclusivity_violation_group, :string
  field :exclusivity_violation_timeline_id, :stable_id
  field :missing_dependency_activity_id, :stable_id
  field :missing_dependency_timeline_id, :stable_id
  field :self_dependency_activity_id, :stable_id
  field :self_dependency_timeline_id, :stable_id
end
