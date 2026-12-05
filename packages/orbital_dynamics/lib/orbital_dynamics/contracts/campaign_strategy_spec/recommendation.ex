defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Recommendation do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "strategy_recommendation.v1"

  field :recommended_branch_id, :stable_id, required: true, nullable: true

  field :approval_status,
        enum([
          "auto_approvable",
          "operator_review_required",
          "blocked_by_policy",
          "not_applicable"
        ]),
        required: true

  field :reason, :string, required: true
  field :ranked_branch_ids, list_of(:stable_id), required: true

  field :tradeoffs, list_of(:object), required: true do
    field :dimension, :string, required: true
    field :baseline, :number, required: true
    field :recommended, :number, required: true
    field :delta, :number, required: true
  end

  field :explanation, list_of(:object), required: true do
    field :type, :string, required: true
    field :action, :string
    field :activity_id, :stable_id
    field :activity_type, :string
    field :antenna_available, :boolean
    field :baseline_branch_id, :stable_id
    field :battery_overuse_wh, :number
    field :branch_actual_downlink_completion_ratio, :number, min: 0, max: 1
    field :branch_collection_ids, list_of(:stable_id)
    field :branch_contact_allocation_approval_statuses, list_of(:string)
    field :branch_contact_allocation_effective_statuses, list_of(:string)
    field :branch_contact_allocation_policy_classifications, list_of(:string)
    field :branch_contact_allocation_reasons, list_of(:string)
    field :branch_contact_allocation_review_statuses, list_of(:string)
    field :branch_contact_allocation_statuses, list_of(:string)
    field :branch_contact_results, list_of(:string)
    field :branch_earliest_starts_at_s, :number
    field :branch_event_count, :integer, min: 0

    field :branch_event_trust_boundary_status_counts, map_of(integer(min: 0)),
      keys: ["declared", "missing"]

    field :branch_event_types, list_of(:string)
    field :branch_feedback_scopes, list_of(:string)
    field :branch_feedback_sources, list_of(:string)
    field :branch_instrument_ids, list_of(:stable_id)
    field :branch_latest_ends_at_s, :number
    field :branch_max_latency_s, :number
    field :branch_missed_downlink_activity_ids, list_of(:stable_id)
    field :branch_objective_ids, list_of(:stable_id)
    field :branch_objective_statuses, list_of(:string)
    field :branch_objective_types, list_of(:string)
    field :branch_partially_timed_source_window_count, :integer, min: 0
    field :branch_partially_timed_source_window_ids, list_of(:stable_id)
    field :branch_payload_ids, list_of(:stable_id)
    field :branch_planned_contacts, :number
    field :branch_planned_downlink_mb, :number
    field :branch_planned_latency_s, :number
    field :branch_product_ids, list_of(:stable_id)
    field :branch_realized_statuses, list_of(:string)
    field :branch_required_contacts, :number
    field :branch_required_downlink_mb, :number
    field :branch_requires_operator_review, :boolean
    field :branch_requires_operator_review_count, :integer, min: 0
    field :branch_scenario_ids, list_of(:stable_id)
    field :branch_source_activity_ids, list_of(:stable_id)
    field :branch_source_objective_statuses, list_of(:string)
    field :branch_source_window_bound_count, :integer, min: 0

    field :branch_source_window_bounds,
          list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.BranchSourceWindowBounds))

    field :branch_source_window_count, :integer, min: 0
    field :branch_source_window_ids, list_of(:stable_id)
    field :branch_source_window_timing_coverage_status, enum(["complete", "partial", "untimed"])
    field :branch_station_reservation_expiration_statuses, list_of(:string)
    field :branch_target_ids, list_of(:stable_id)
    field :branch_transition_categories, list_of(:string)
    field :branch_transition_reasons, list_of(:string)
    field :branch_transition_types, list_of(:string)
    field :branch_untimed_source_window_count, :integer, min: 0
    field :branch_untimed_source_window_ids, list_of(:stable_id)

    field :classification,
          enum(["auto_approvable", "operator_review_required", "blocked_by_policy"])

    field :combined_source_branch_ids, list_of(:stable_id)
    field :degraded, :boolean
    field :direction, :string
    field :downlink_shortfall_mb, :number
    field :feasibility_status, :string
    field :first_resource_pressure_activity_id, :stable_id
    field :first_resource_pressure_activity_type, :string
    field :first_resource_pressure_direction, :string
    field :first_resource_pressure_ground_station_id, :stable_id
    field :first_resource_pressure_kind, :string
    field :first_resource_pressure_starts_at_s, :number
    field :first_resource_pressure_station_calendar_directions, list_of(:string)
    field :first_resource_pressure_station_calendar_entry_id, :stable_id
    field :first_resource_pressure_station_calendar_provider_entry_id, :stable_id
    field :first_resource_pressure_station_calendar_provider_id, :stable_id
    field :ground_station_id, :stable_id
    field :missed_target_ids, list_of(:stable_id)
    field :objective, :string
    field :payload_available, :boolean
    field :peak_battery_overuse_wh, :number
    field :peak_downlink_shortfall_mb, :number
    field :peak_storage_overflow_mb, :number
    field :pressure_kind, :string
    field :reason, :string
    field :recommended_branch_id, :stable_id
    field :requires_approval, :boolean
    field :resource_pressure_status, :string
    field :resource_pressure_types, list_of(:string)
    field :risk_type, :string
    field :satisfied_target_ids, list_of(:stable_id)
    field :scenario_id, :stable_id
    field :severity, :string
    field :spacecraft_id, :stable_id
    field :starts_at_s, :number
    field :station_calendar_directions, list_of(:string)
    field :station_calendar_entry_id, :stable_id
    field :station_calendar_provider_entry_id, :stable_id
    field :station_calendar_provider_id, :stable_id
    field :station_reservation_expiration_status, :string
    field :storage_overflow_mb, :number
    field :summary, :string
    field :target_id, :stable_id
  end

  field :risks_remaining,
        list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.RiskIndicators)),
        required: true

  field :requires_approval,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.ApprovalRequirements)
        ),
        required: true

  field :authority_context,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.AuthorityContextEvaluation)

  field :counterfactual, :object, closed: true do
    field :branch_id, :stable_id, required: true
    field :score, :number, required: true

    field :branch_score_term_identity, :object, required: true, closed: true do
      field :algorithm, :string,
        required: true,
        const: "erlang_term_to_binary_deterministic_sha256.v1"

      field :sha256, :string, required: true, pattern: "^[0-9a-f]{64}$"
    end

    field :status,
          enum(["eligible", "infeasible", "policy_blocked", "infeasible_and_policy_blocked"]),
          required: true

    field :eligible, :boolean, required: true

    field :hard_feasibility,
          nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.HardFeasibility),
          required: true

    field :policy_blocker, :map, required: true, nullable: true
    field :blocker_reasons, list_of(:string), required: true
    field :review_only, :boolean, required: true, const: true
    field :importable, :boolean, required: true, const: false
  end

  field :eligibility_status, :string
  field :status, :string
end
