defmodule OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.Rows do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :id, :stable_id, required: true
  field :candidate_id, :stable_id, required: true
  field :rejection_status, enum(["rejected", "not_rejected"]), required: true

  field :rejection_reasons,
        list_of(
          enum({OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_reasons})
        ),
        required: true

  field :reason_count, :integer, required: true, min: 0
  field :reviewable, :boolean, required: true

  field :required_operator_action,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_actions}),
        required: true

  field :activity_context,
        nested(OrbitalDynamics.CandidateRefresh.CandidateRejectionReportSpec.ActivityContext),
        required: true

  field :activity_id, :stable_id
  field :activity_type, :string
  field :actual_margin, :number
  field :declared_rejection_reasons, list_of(:string)

  field :operational_kind,
        enum([
          "activity",
          "attitude",
          "coast",
          "command",
          "contact",
          "health_check",
          "maneuver",
          "observation"
        ])

  field :primary_rejection_reason,
        enum({OrbitalDynamics.Timeline, :capabilities, [], :candidate_rejection_reasons})

  field :required_margin, :number
  field :source_window_id, :stable_id
  field :source_window_type, :string
  field :timeline_id, :stable_id
  field :violated_constraint, :string
end
