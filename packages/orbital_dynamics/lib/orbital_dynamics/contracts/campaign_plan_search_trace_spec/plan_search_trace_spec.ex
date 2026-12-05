defmodule OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_plan_search_trace.v1",
    family: "campaign_plan_search_trace",
    version: 1,
    nested_contracts: []

  schema_contract_field()
  field :id, :stable_id, required: true
  field :plan_id, :stable_id, required: true
  field :status, enum(["selected_plan", "no_selected_plan"]), required: true
  field :selection_contract, :string, required: true, const: "v1_outer_local_search_inner_greedy"

  field :objective, :string,
    required: true,
    const: "maximize first ranked timeline aggregate score"

  field :objective_direction, :string, required: true, const: "maximize"

  field :base_scoring_policy,
        nested(OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.BaseScoringPolicy),
        required: true

  field :selected_scoring_policy,
        nested(OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.BaseScoringPolicy),
        required: true,
        nullable: true

  field :searched_scoring_policy_keys,
        list_of(
          enum([
            "target_value_weight",
            "contact_value_weight",
            "eclipse_penalty_weight",
            "downlink_rate_mb_s",
            "activity_count_penalty",
            "required_downlink_mb",
            "downlink_completion_weight",
            "timeline_precondition_weight",
            "resource_projection_weight"
          ])
        ), required: true, min: 1, schema: %{"uniqueItems" => true}

  field :fixed_constraints, :map, required: true, schema: %{"additionalProperties" => true}
  field :selected_alternative_id, :stable_id, required: true, nullable: true

  field :selected_alternative,
        nested(OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.SelectedAlternative),
        required: true,
        nullable: true

  field :selected_timeline_scenario_id, :stable_id, required: true, nullable: true
  field :selected_timeline_score, :number, required: true, nullable: true

  field :selected_activity_ids, list_of(:stable_id),
    required: true,
    schema: %{"uniqueItems" => true}

  field :selected_activity_count, :integer, required: true, min: 0

  field :search_root, :object, required: true, closed: true do
    field :binding_contract, :string, required: true, const: "campaign_plan_search_root.v1"
    field :id, :stable_id, required: true
    field :plan_id, :stable_id, required: true

    field :base_scoring_policy,
          nested(OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.BaseScoringPolicy),
          required: true

    field :fixed_constraints, :map, required: true
    field :source_evidence_registry, :map, required: true
    field :source_evidence_registry_entries, list_of(:map), required: true
    field :source_candidate_evidence, list_of(:map), required: true
    field :alternative_plan_bindings, list_of(:map), required: true
  end

  field :search_result, :object, required: true do
    field :model, :string, required: true, const: "deterministic_bounded_axis_step_local_search"

    field :objective, :string,
      required: true,
      const: "maximize first ranked timeline aggregate score"

    field :objective_direction, :string, required: true, const: "maximize"
    field :seed_id, :stable_id, required: true
    field :seed_score, :number, required: true
    field :selected_id, :stable_id, required: true, nullable: true
    field :selected_score, :number, required: true, nullable: true
    field :improved, :boolean, required: true
    field :improvement_from_seed, :number, required: true, nullable: true
    field :evaluated_count, :integer, required: true, min: 0
    field :eligible_count, :integer, required: true, min: 0
    field :infeasible_count, :integer, required: true, min: 0
    field :feasibility_mode, :string, required: true, const: "hard"
    field :source_evidence_registry, :map, required: true

    field :candidate_feasibility_evaluations, :json_term,
      required: true,
      schema: %{
        "items" => %{
          "additionalProperties" => true,
          "required" => [
            "schema_contract",
            "mode",
            "alternative_id",
            "parameter_revision",
            "parameter_content_identity",
            "source_evidence_registry_id",
            "spacecraft_id",
            "status",
            "eligible",
            "evidence_bindings",
            "threshold_evaluations",
            "blocker_reasons",
            "blockers",
            "model_limits"
          ],
          "type" => "object"
        },
        "type" => "array"
      }

    field :recommendation_outcome, :map, required: true
    field :feasibility_transition, :map, required: true, nullable: true

    field :alternatives,
          list_of(
            nested(OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.SelectedAlternative)
          ), required: true, min: 1

    field :rejected_moves, list_of(:map), required: true
    field :neighborhood, :map, required: true
    field :deterministic_ordering, list_of(:string), required: true
    field :model_limits, list_of(:string), required: true
    field :assumptions, :map, required: true
  end

  # Transitional bridge (SPEC_GUIDE, "Bridging"): cross-field and replay checks stay in the
  # hand-written validator; primitive field checks are derived above and run first.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.CampaignPlanner.PlanSearchTraceSpec.Checks.validate_trace(
        [],
        path,
        artifact,
        []
      )
end
