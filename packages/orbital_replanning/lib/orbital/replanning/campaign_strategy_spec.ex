defmodule Orbital.Replanning.CampaignStrategySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_strategy.v5",
    revision: 2,
    family: "campaign_strategy",
    version: 5,
    semantic_checks: :after_own_primitives,
    nested_contracts: [
      "strategy_branch.v2",
      "strategy_recommendation.v3",
      "branch_comparison_report.v1",
      "ranking_comparison_report.v1",
      "score_term_report.v1",
      "objective_tradeoff_report.v1",
      "pareto_frontier_report.v1",
      "approval_requirement.v2",
      "authority_context.v2",
      "operator_review_package.v2",
      "scheduler_handoff_manifest.v2"
    ]

  schema_version_field()
  field :generated_at, :string, required: true
  field :planner, :string, required: true, const: "campaign_planner.v3"
  field :source_plan_id, :stable_id, required: true
  field :mission_state_snapshot, :map, required: true

  field :branches, list_of(nested(Orbital.Replanning.CampaignStrategySpec.Branches)),
    required: true

  field :recommendation,
        nested(Orbital.Replanning.CampaignStrategySpec.Recommendation),
        required: true

  field :strategy_policy, :object, required: true do
    field :approval_load_weight, :number
    field :asset_balance_weight, :number
    field :coverage_weight, :number
    field :downlink_completion_weight, :number
    field :fuel_preservation_weight, :number
    field :latency_weight, :number
    field :mission_value_weight, :number
    field :priority_commitment_weight, :number
    field :probability_weight, :number
    field :revisit_weight, :number
    field :risk_weight, :number
    field :schedule_stability_weight, :number
  end

  field :approval_policy, nested(Orbital.Campaign.Planner.SpecFragments.ApprovalPolicy),
    required: true

  field :operational_feedback,
        nested(Orbital.Campaign.Planner.SpecFragments.SourceCandidateRefreshOperationalFeedback),
        required: true

  field :assumptions, :map, required: true
  field :provenance, :map, required: true
  field :strategy_metadata, :map, required: true
  field :branch_comparison_report, contract("branch_comparison_report.v1")
  field :ranking_comparison_report, contract("ranking_comparison_report.v1")
  field :operator_review_package, contract("operator_review_package.v2")
  field :source_repair_id, :stable_id, nullable: true

  field :score_term_report, :object do
    field :schema_contract, :string,
      required: true,
      description: "Stable executable contract identifier",
      const: "score_term_report.v1"

    field :model,
          enum([
            "ranked_timeline_score_terms",
            "repair_score_terms",
            "strategy_branch_score_terms"
          ]),
          required: true

    field :source, :string, required: true
    field :row_count, :integer, required: true, min: 0
    field :score_term_keys, list_of(:string), required: true

    field :rows, list_of(:object), required: true do
      field :id, :stable_id, required: true
      field :rank, :integer, required: true
      field :scenario_id, :stable_id, required: true
      field :term_key, :string, required: true
      field :value, :number, required: true
      field :timeline_score, :number, required: true
      field :selected, :boolean, required: true
    end

    field :assumptions, :map, required: true

    field :model_limits,
          list_of(
            enum([
              "deterministic_score_explainability_only",
              "score_policy_supplied_by_request",
              "no_solver_execution",
              "not_calibrated_from_operational_outcomes"
            ])
          )
  end

  field :objective_tradeoff_report, :object do
    field :schema_contract, :string,
      required: true,
      description: "Stable executable contract identifier",
      const: "objective_tradeoff_report.v1"

    field :model,
          enum([
            "ranked_timeline_score_term_tradeoffs",
            "repair_score_term_tradeoffs",
            "strategy_branch_score_term_tradeoffs"
          ]),
          required: true

    field :objective, :string, required: true
    field :ranking_count, :integer, required: true, min: 0
    field :score_term_keys, list_of(:string), required: true

    field :tradeoffs, list_of(:object), required: true do
      field :rank, :integer, required: true
      field :scenario_id, :stable_id, required: true
      field :score, :number, required: true
      field :score_delta_from_selected, :number, required: true
      field :activity_count, :integer, required: true, min: 0
      field :score_terms, map_of(:number), required: true
      field :activity_ids, list_of(:string), required: true
      field :selected_contact_count, :integer, min: 0
      field :selected_observation_count, :integer, min: 0
    end

    field :assumptions, :map, required: true

    field :model_limits,
          list_of(
            enum([
              "deterministic_score_explainability_only",
              "score_policy_supplied_by_request",
              "no_solver_execution",
              "not_calibrated_from_operational_outcomes"
            ])
          )

    field :policy, :map, schema: %{"additionalProperties" => true}
  end

  field :pareto_frontier_report, :object do
    field :schema_contract, :string,
      required: true,
      description: "Stable executable contract identifier",
      const: "pareto_frontier_report.v1"

    field :model, :string, required: true, const: "objective_vector_pareto_frontier"
    field :source, :string, required: true
    field :alternative_count, :integer, required: true, min: 0
    field :objective_count, :integer, required: true, min: 0
    field :frontier_count, :integer, required: true, min: 0
    field :dominated_count, :integer, required: true, min: 0
    field :frontier_ids, list_of(:stable_id), required: true
    field :dominated_ids, list_of(:stable_id), required: true
    field :objective_directions, :map, required: true, schema: %{"additionalProperties" => true}

    field :rows, list_of(:object), required: true do
      field :id, :stable_id, required: true
      field :scenario_id, :stable_id, required: true
      field :objective_values, map_of(:number), required: true
      field :objective_keys, list_of(:string), required: true
      field :frontier, :boolean, required: true
      field :dominated_by_ids, list_of(:stable_id), required: true
      field :dominates_ids, list_of(:stable_id), required: true
    end

    field :assumptions, :map, required: true, schema: %{"additionalProperties" => true}

    field :model_limits,
          list_of(
            enum([
              "deterministic_pareto_summary_only",
              "not_an_optimizer_or_solver",
              "missing_objectives_do_not_dominate",
              "not_calibrated_from_operational_outcomes"
            ])
          )
  end

  field :operational_feedback_provenance, :object do
    field :model, :string,
      required: true,
      const: "deterministic_merge_explicit_overrides_mission_state_overrides_prior_plan"

    field :merge_order, list_of(:string), required: true
    field :input_keys, list_of(:string), required: true
    field :effective_sources, map_of(:string), required: true
    field :overridden_sources, map_of(list_of(:string)), required: true
    field :source_count, :integer, required: true, min: 0

    field :sources, list_of(:object), required: true do
      field :source, :string, required: true
      field :input_keys, list_of(:string), required: true
    end

    field :explicit_request_override, :boolean, required: true
  end

  field :eligibility_status, :string

  field :authority_context,
        nested(Orbital.Replanning.CampaignStrategySpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(Orbital.Replanning.CampaignStrategySpec.AuthorityContextEvaluation)

  field :recommendation_eligibility, :object, closed: true do
    field :schema_contract, :string,
      required: true,
      const: "strategy_recommendation_eligibility.v1"

    field :mode, :string, required: true, const: "hard"
    field :status, enum(["recommendable", "no_recommendable_branch"]), required: true
    field :selected_branch_id, :stable_id, required: true, nullable: true
    field :eligible_ranked_branch_ids, list_of(:stable_id), required: true
    field :branch_count, :integer, required: true, min: 0
    field :eligible_count, :integer, required: true, min: 0
    field :rejected_count, :integer, required: true, min: 0

    field :source_evidence_registry, :object, required: true, closed: true do
      field :schema_contract, :string,
        required: true,
        const: "local_search_source_evidence_registry.v2"

      field :id, :stable_id, required: true

      field :trust_boundary, :string,
        required: true,
        const: "caller_supplied_trusted_composition_snapshot"

      field :entries, map_of(nested(Orbital.Replanning.CampaignStrategySpec.RegistryEntry)),
        required: true,
        key_pattern: Orbital.Artifact.StableIdValidation.pattern()
    end

    field :evaluations,
          list_of(nested(Orbital.Replanning.CampaignStrategySpec.Evaluations)),
          required: true

    field :counterfactual,
          one_of([:null, nested(Orbital.Replanning.CampaignStrategySpec.Counterfactual)]),
          required: true

    field :deterministic_ordering, :string,
      required: true,
      const: "eligible score descending then branch_id ascending"

    field :model_limits, list_of(:string), required: true
  end

  field :scheduler_handoff_manifest,
        nested(Orbital.Replanning.CampaignStrategySpec.SchedulerHandoffManifest)

  # Cross-field and replay checks the declarations cannot express. Embedded artifacts validate
  # through their own contracts, so the checks tolerate invalid ones.
  def semantic_checks(artifact, _path),
    do: Orbital.Replanning.Contracts.CampaignStrategySpec.Checks.validate([], artifact)
end
