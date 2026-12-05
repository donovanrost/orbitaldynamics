defmodule OrbitalDynamics.CampaignPlanner.StrategyBranchSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "strategy_branch.v1",
    family: "strategy_branch",
    version: 1,
    nested_contracts: ["policy_decision.v1", "approval_requirement.v1"]

  schema_contract_field()
  field :branch_id, :stable_id, required: true
  field :probability, :number, required: true, min: 0.0, max: 1.0

  field :events, list_of(nested(OrbitalDynamics.CampaignPlanner.SpecFragments.Events)),
    required: true

  field :candidate_plan, :map, required: true, schema: %{"additionalProperties" => true}
  field :repair_result, :map, required: true, schema: %{"additionalProperties" => true}
  field :score, :number, required: true
  field :score_terms, map_of(:number), required: true
  field :warnings, list_of(:string), required: true

  field :risk_indicators, list_of(:object), required: true do
    field :type, :string, required: true
    field :severity, :string, required: true
    field :reason, :string, required: true
    field :collection_id, :stable_id
    field :collection_ids, list_of(:stable_id)
    field :contact_result, :string
    field :contact_results, list_of(:string)
    field :derivation_reasons, list_of(:string)
    field :feedback_scope, :string
    field :feedback_scopes, list_of(:string)
    field :feedback_source, :string
    field :feedback_sources, list_of(:string)
    field :first_resource_pressure_station_calendar_provider_entry_id, :stable_id
    field :first_resource_pressure_station_calendar_provider_id, :stable_id
    field :instrument_id, :stable_id
    field :instrument_ids, list_of(:stable_id)
    field :latency_objective, :boolean
    field :max_latency_s, :number
    field :missed_downlink_activity_id, :stable_id
    field :missed_downlink_activity_ids, list_of(:stable_id)
    field :objective_id, :stable_id
    field :objective_ids, list_of(:stable_id)
    field :objective_status, :string
    field :objective_statuses, list_of(:string)
    field :objective_type, :string
    field :objective_types, list_of(:string)
    field :payload_id, :stable_id
    field :payload_ids, list_of(:stable_id)
    field :planned_contacts, :number
    field :planned_downlink_mb, :number
    field :planned_latency_s, :number
    field :product_id, :stable_id
    field :product_ids, list_of(:stable_id)
    field :provider_counteroffer_cost_delta, :number
    field :provider_counteroffer_duration_delta_s, :number
    field :provider_counteroffer_end_delta_s, :number
    field :provider_counteroffer_ends_at_s, :number
    field :provider_counteroffer_id, :stable_id
    field :provider_counteroffer_lock_deadline_s, :number
    field :provider_counteroffer_reason_code, :string
    field :provider_counteroffer_start_delta_s, :number
    field :provider_counteroffer_starts_at_s, :number
    field :provider_counteroffer_status, :string
    field :realized_status, :string
    field :realized_statuses, list_of(:string)
    field :required_contacts, :number
    field :required_downlink_mb, :number
    field :source_activity_id, :stable_id
    field :source_activity_ids, list_of(:stable_id)
    field :source_objective_status, :string
    field :source_objective_statuses, list_of(:string)
    field :source_provider_counteroffer, :map
    field :station_calendar_provider_entry_id, :stable_id
    field :station_calendar_provider_id, :stable_id
    field :station_reservation_expiration_status, :string
    field :target_id, :stable_id
    field :target_ids, list_of(:stable_id)
    field :trust_boundaries, :json_term
    field :trust_boundary, :string
    field :value, :json_term
  end

  field :approval_status,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_requirements,
        list_of(nested(OrbitalDynamics.CampaignPlanner.StrategyBranchSpec.ApprovalRequirements)),
        required: true

  field :policy_decision, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.PolicyDecision),
    required: true

  field :label, :string
  field :derived_source, :string
  field :resource_impacts, :map, schema: %{"additionalProperties" => true}

  field :tradeoffs, list_of(:object) do
    field :dimension, :string, required: true
    field :baseline, :number, required: true
    field :recommended, :number, required: true
    field :delta, :number, required: true
  end

  field :resource_projection_report, :map, schema: %{"additionalProperties" => true}

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do: OrbitalDynamics.Contracts.CampaignArtifactValidation.validate_branch([], path, artifact)
end
