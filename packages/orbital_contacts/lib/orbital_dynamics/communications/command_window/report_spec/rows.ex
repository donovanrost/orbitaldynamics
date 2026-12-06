defmodule OrbitalDynamics.Communications.CommandWindow.ReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:id, :stable_id, required: true)
  field(:rank, :integer, required: true)
  field(:activity_id, :stable_id, required: true)
  field(:timeline_id, :stable_id, required: true)
  field(:activity_type, :string, required: true)

  field(
    :window_type,
    enum([
      "command_window",
      "tracking_window",
      "uplink_window",
      "health_check_window",
      "command_context_window"
    ]),
    required: true
  )

  field(:starts_at_s, :number, required: true)
  field(:ends_at_s, :number, required: true)
  field(:status, :string, required: true)
  field(:approval_status, :string, required: true)
  field(:locked, :boolean, required: true)
  field(:required_operator_action, :string, required: true)
  field(:execution_boundary, :string, required: true)
  field(:scheduler_handoff_status, :string, required: true)
  field(:has_source_window, :boolean, required: true)
  field(:has_scheduler_handoff, :boolean, required: true)
  field(:timeline_identity, :map, required: true, schema: %{"additionalProperties" => true})
  field(:activity_context, nested(OrbitalDynamics.Communications.SpecFragments.ActivityContext))
  field(:approval_requirements, :list)
  field(:approval_rule_matches, :list)
  field(:scheduler_handoff_type, :string)
  field(:dependency_activity_ids, list_of(:stable_id))
  field(:dependency_timeline_ids, list_of(:stable_id))
  field(:direction, :string)
  field(:exclusive_with_activity_ids, list_of(:stable_id))
  field(:exclusive_with_timeline_ids, list_of(:stable_id))
  field(:ground_station_id, :string)
  field(:operator_action_reason, :string)
  field(:policy_decision, nested(OrbitalDynamics.Communications.SpecFragments.PolicyDecision))
  field(:scenario_id, :stable_id)
  field(:source_window_id, :string)
  field(:source_window_type, :string)

  def semantic_checks(row, path),
    do: Orbital.Artifact.PrimitiveValidation.validate_interval([], path, row)
end
