defmodule Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ContactIntents do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string, required: true, const: "contact_intent.v2"
  field :id, :stable_id, required: true
  field :activity_id, :stable_id, required: true
  field :scenario_id, :stable_id, required: true
  field :ground_station_id, :stable_id, required: true

  field :direction, enum(["downlink", "uplink", "command", "tracking", "health_check"]),
    required: true

  field :starts_at_s, :number, required: true
  field :ends_at_s, :number, required: true
  field :activity_type, :string

  field :approval_requirements,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ApprovalRequirements)
        )

  field :approval_rule_matches,
        list_of(
          nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.ApprovalRuleMatches)
        )

  # Passive intents (no policy decision) carry "not_evaluated"; the old validator only checked the
  # three policy classifications when a policy decision was present (BUG-INT-4).
  field :approval_status,
        enum([
          "auto_approvable",
          "operator_review_required",
          "blocked_by_policy",
          "not_evaluated"
        ])

  field :scheduler_handoff, :map, schema: %{"additionalProperties" => true}
  field :capacity_fraction, :number, min: 0.0, max: 1.0
  field :capacity_fraction_max, :number, min: 0.0, max: 1.0
  field :capacity_fraction_min, :number, min: 0.0, max: 1.0
  field :estimated_throughput_mb, :number

  field :model_limits,
        list_of(
          enum([
            "no_command_execution",
            "no_link_budget_model",
            "no_provider_reservation",
            "no_schedule_mutation",
            "station_availability_is_declared_or_not_evaluated"
          ])
        )

  field :policy_decision,
        nested(Orbital.Campaign.CandidateRefresh.CandidateRefreshSpec.PolicyDecision2)

  field :schedule_conflict_status, :string
  field :source_window_id, :stable_id
  field :spacecraft_id, :stable_id
  field :station_availability, :string
  field :station_contention_status, :string
  field :station_reservation_expires_at_s, :number
  field :station_reservation_id, :stable_id
  field :station_reservation_status, :string
  field :station_reserved_by, :string
  field :timeline_id, :stable_id

  field :timeline_identity, :object do
    field :activity_id, :stable_id
    field :activity_type, :string
    field :scenario_id, :stable_id
    field :source_window_id, :stable_id
    field :subject_id, :string
    field :timeline_id, :stable_id
  end
end
