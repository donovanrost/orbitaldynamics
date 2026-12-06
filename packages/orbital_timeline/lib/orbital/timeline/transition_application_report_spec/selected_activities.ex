defmodule Orbital.Timeline.TransitionApplicationReportSpec.SelectedActivities do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field(:activity_id, :stable_id, required: true)
  field(:timeline_id, :stable_id, required: true)
  field(:activity_type, :string, required: true)

  field(:status, enum({Orbital.Timeline, :capabilities, [], :activity_statuses}),
    required: true
  )

  field(:approval_status, enum({Orbital.Timeline, :capabilities, [], :approval_statuses}),
    required: true
  )

  field(:locked, :boolean, required: true)
  field(:has_source_window, :boolean, required: true)
  field(:has_scheduler_handoff, :boolean, required: true)

  field :timeline_identity, :object, required: true do
    field(:activity_id, :stable_id)
    field(:activity_type, :string)
    field(:scenario_id, :stable_id)
    field(:source_window_id, :stable_id)
    field(:subject_id, :string)
    field(:timeline_id, :stable_id)
  end

  field(:activity_context, nested(Orbital.Activity.ArtifactFragments.ActivityContext))
  field(:allow_overlap, :boolean)
  field(:approved, :boolean)

  field(
    :scheduler_handoff_status,
    enum({Orbital.Timeline, :capabilities, [], :scheduler_handoff_statuses})
  )

  field(:command_window_id, :string)
  field(:command_window_type, :string)
  field(:dependency_cycle_activity_ids, list_of(:stable_id))
  field(:dependency_cycle_timeline_ids, list_of(:stable_id))
  field(:dependency_order_violation_activity_ids, list_of(:stable_id))
  field(:dependency_order_violation_timeline_ids, list_of(:stable_id))
  field(:duplicate_dependency_activity_ids, list_of(:stable_id))
  field(:duplicate_dependency_timeline_ids, list_of(:stable_id))
  field(:duplicate_exclusivity_activity_ids, list_of(:stable_id))
  field(:duplicate_exclusivity_timeline_ids, list_of(:stable_id))
  field(:ends_at_s, :number)
  field(:exclusivity_violation_activity_ids, list_of(:stable_id))
  field(:exclusivity_violation_timeline_ids, list_of(:stable_id))
  field(:execution_boundary, enum(["planned_not_commanded"]))
  field(:missing_dependency_activity_ids, list_of(:stable_id))
  field(:missing_dependency_timeline_ids, list_of(:stable_id))

  field(
    :operational_kind,
    enum({Orbital.Timeline, :capabilities, [], :operational_kinds})
  )

  field(:operator_action_reason, :string)
  field(:protection_category, :string)
  field(:protection_decision, :string)
  field(:protection_reason, :string)

  field(
    :required_operator_action,
    enum({Orbital.Timeline, :capabilities, [], :required_operator_actions})
  )

  field(:self_dependency_activity_ids, list_of(:stable_id))
  field(:self_dependency_timeline_ids, list_of(:stable_id))
  field(:starts_at_s, :number)
  field(:target_id, :stable_id)
  field(:timeline_integrity_issue_count, :integer, min: 0)

  field(
    :timeline_integrity_issue_types,
    list_of(enum({Orbital.Timeline, :capabilities, [], :timeline_integrity_issue_types}))
  )

  field(:timeline_integrity_issues, list_of(:map))
  field(:timeline_integrity_status, :string)
end
