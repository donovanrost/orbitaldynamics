defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SourceCandidateRejection do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :activity_context, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ActivityContext)
  field :activity_id, :stable_id
  field :activity_type, :string
  field :actual_margin, :number
  field :candidate_id, :stable_id
  field :declared_rejection_reasons, list_of(:string)
  field :id, :stable_id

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
        enum([
          "no_access_window",
          "no_target_visibility_window",
          "eclipse_conflict",
          "battery_margin_too_low",
          "storage_full",
          "fuel_margin_too_low",
          "payload_unavailable",
          "antenna_unavailable",
          "station_unavailable",
          "station_reserved",
          "station_capacity_reduced",
          "contact_too_short",
          "target_already_satisfied",
          "better_spacecraft_assigned",
          "overlaps_locked_timeline_item",
          "command_authority_missing",
          "policy_blocked",
          "stale_state",
          "model_incompatible",
          "quality_gate_failed",
          "invalid_candidate_input",
          "declared_rejection"
        ])

  field :reason_count, :integer, min: 0

  field :rejection_reasons,
        list_of(
          enum([
            "no_access_window",
            "no_target_visibility_window",
            "eclipse_conflict",
            "battery_margin_too_low",
            "storage_full",
            "fuel_margin_too_low",
            "payload_unavailable",
            "antenna_unavailable",
            "station_unavailable",
            "station_reserved",
            "station_capacity_reduced",
            "contact_too_short",
            "target_already_satisfied",
            "better_spacecraft_assigned",
            "overlaps_locked_timeline_item",
            "command_authority_missing",
            "policy_blocked",
            "stale_state",
            "model_incompatible",
            "quality_gate_failed",
            "invalid_candidate_input",
            "declared_rejection"
          ])
        )

  field :rejection_status, enum(["rejected", "not_rejected"])
  field :required_margin, :number
  field :required_operator_action, enum(["none", "review_candidate_rejection"])
  field :reviewable, :boolean
  field :source_window_id, :stable_id
  field :source_window_type, :string
  field :timeline_id, :stable_id
  field :violated_constraint, :string
end
