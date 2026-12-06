defmodule OrbitalDynamics.CampaignPlanner.CampaignStrategySpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_strategy.v4",
    family: "campaign_strategy",
    version: 4,
    semantic_checks: :after_own_primitives,
    nested_contracts: [
      "strategy_branch.v2",
      "strategy_recommendation.v2",
      "branch_comparison_report.v1",
      "ranking_comparison_report.v1",
      "score_term_report.v1",
      "objective_tradeoff_report.v1",
      "pareto_frontier_report.v1",
      "approval_requirement.v2",
      "authority_context.v1",
      "operator_review_package.v2",
      "scheduler_handoff_manifest.v2"
    ]

  schema_version_field()
  field :generated_at, :string, required: true
  field :planner, :string, required: true, const: "campaign_planner.v3"
  field :source_plan_id, :stable_id, required: true
  field :mission_state_snapshot, :map, required: true

  field :branches, list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Branches)),
    required: true

  field :recommendation,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Recommendation),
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

  field :approval_policy, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalPolicy),
    required: true

  field :operational_feedback,
        nested(
          OrbitalDynamics.CampaignPlanner.SpecFragments.SourceCandidateRefreshOperationalFeedback
        ),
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
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.AuthorityContextEvaluation)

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
        const: "local_search_source_evidence_registry.v1"

      field :id, :stable_id, required: true

      field :trust_boundary, :string,
        required: true,
        const: "caller_supplied_trusted_composition_snapshot"

      field :entries, :json_term,
        required: true,
        schema: %{
          "additionalProperties" => %{
            "additionalProperties" => false,
            "properties" => %{
              "downlink_link_budget_id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => "string"
              },
              "parameter_content_identity" => %{
                "additionalProperties" => false,
                "properties" => %{
                  "algorithm" => %{
                    "const" => "erlang_term_to_binary_deterministic_sha256.v1",
                    "type" => "string"
                  },
                  "sha256" => %{"pattern" => "^[0-9a-f]{64}$", "type" => "string"}
                },
                "required" => ["algorithm", "sha256"],
                "type" => "object"
              },
              "parameter_revision" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => "string"
              },
              "resource_state_trace_id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => "string"
              }
            },
            "required" => [
              "parameter_revision",
              "parameter_content_identity",
              "resource_state_trace_id",
              "downlink_link_budget_id"
            ],
            "type" => "object"
          },
          "propertyNames" => %{"pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])"},
          "type" => "object"
        }
    end

    field :evaluations,
          list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.Evaluations)),
          required: true

    field :counterfactual, :json_term,
      required: true,
      schema: %{
        "oneOf" => [
          %{"type" => "null"},
          %{
            "additionalProperties" => false,
            "properties" => %{
              "blocker_reasons" => %{"items" => %{"type" => "string"}, "type" => "array"},
              "branch_id" => %{
                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                "type" => "string"
              },
              "branch_score_term_identity" => %{
                "additionalProperties" => false,
                "properties" => %{
                  "algorithm" => %{
                    "const" => "erlang_term_to_binary_deterministic_sha256.v1",
                    "type" => "string"
                  },
                  "sha256" => %{"pattern" => "^[0-9a-f]{64}$", "type" => "string"}
                },
                "required" => ["algorithm", "sha256"],
                "type" => "object"
              },
              "eligible" => %{"type" => "boolean"},
              "hard_feasibility" => %{
                "additionalProperties" => false,
                "properties" => %{
                  "alternative_id" => %{
                    "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                    "type" => "string"
                  },
                  "blocker_reasons" => %{"items" => %{"type" => "string"}, "type" => "array"},
                  "blockers" => %{
                    "items" => %{
                      "additionalProperties" => false,
                      "properties" => %{
                        "actual" => %{"type" => "number"},
                        "metric" => %{"type" => "string"},
                        "operator" => %{"type" => "string"},
                        "reason" => %{"type" => "string"},
                        "threshold" => %{"type" => "number"}
                      },
                      "required" => ["reason"],
                      "type" => "object"
                    },
                    "type" => "array"
                  },
                  "eligible" => %{"type" => "boolean"},
                  "evidence_bindings" => %{
                    "additionalProperties" => false,
                    "properties" => %{
                      "downlink_link_budget" => %{
                        "oneOf" => [
                          %{"type" => "null"},
                          %{
                            "additionalProperties" => false,
                            "properties" => %{
                              "expected_id" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              },
                              "id" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              },
                              "revision" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              }
                            },
                            "required" => ["id", "expected_id"],
                            "type" => "object"
                          }
                        ]
                      },
                      "resource_state_trace" => %{
                        "oneOf" => [
                          %{"type" => "null"},
                          %{
                            "additionalProperties" => false,
                            "properties" => %{
                              "expected_id" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              },
                              "id" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              },
                              "revision" => %{
                                "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                                "type" => ["string", "null"]
                              }
                            },
                            "required" => ["id", "expected_id"],
                            "type" => "object"
                          }
                        ]
                      }
                    },
                    "required" => ["resource_state_trace", "downlink_link_budget"],
                    "type" => "object"
                  },
                  "mode" => %{"const" => "hard", "type" => "string"},
                  "model_limits" => %{
                    "items" => %{
                      "enum" => [
                        "caller_supplied_candidate_evidence_only",
                        "caller_supplied_trusted_composition_registry_not_authentication",
                        "no_registry_signature_or_authentication",
                        "coordinated_registry_and_artifact_replacement_out_of_scope",
                        "one_resource_state_trace_per_candidate",
                        "one_downlink_link_budget_per_candidate",
                        "registry_routes_candidate_parameters_to_exact_source_artifact_ids",
                        "one_resource_state_threshold_per_candidate",
                        "one_downlink_threshold_per_candidate",
                        "resource_threshold_uses_semantically_validated_trace_states",
                        "downlink_completion_uses_supported_volume_and_declared_required_volume",
                        "no_cross_candidate_resource_allocation",
                        "no_operational_calibration_or_network_truth",
                        "no_schedule_mutation_or_post_ranking_repair",
                        "no_solver_execution"
                      ],
                      "type" => "string"
                    },
                    "type" => "array"
                  },
                  "parameter_content_identity" => %{
                    "oneOf" => [
                      %{"type" => "null"},
                      %{
                        "additionalProperties" => false,
                        "properties" => %{
                          "algorithm" => %{
                            "const" => "erlang_term_to_binary_deterministic_sha256.v1",
                            "type" => "string"
                          },
                          "sha256" => %{"pattern" => "^[0-9a-f]{64}$", "type" => "string"}
                        },
                        "required" => ["algorithm", "sha256"],
                        "type" => "object"
                      }
                    ]
                  },
                  "parameter_revision" => %{
                    "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                    "type" => ["string", "null"]
                  },
                  "schema_contract" => %{
                    "const" => "candidate_feasibility.v1",
                    "type" => "string"
                  },
                  "source_evidence_registry_id" => %{
                    "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                    "type" => "string"
                  },
                  "spacecraft_id" => %{
                    "pattern" => "^[A-Za-z0-9][A-Za-z0-9._:@-]*(?![\\s\\S])",
                    "type" => ["string", "null"]
                  },
                  "status" => %{"enum" => ["feasible", "infeasible"], "type" => "string"},
                  "threshold_evaluations" => %{
                    "items" => %{
                      "additionalProperties" => false,
                      "properties" => %{
                        "actual" => %{"type" => "number"},
                        "metric" => %{"type" => "string"},
                        "operator" => %{"type" => "string"},
                        "required_volume_mb" => %{"type" => "number"},
                        "source_contract" => %{"type" => "string"},
                        "status" => %{"enum" => ["pass", "fail"], "type" => "string"},
                        "supported_volume_mb" => %{"type" => "number"},
                        "threshold" => %{"type" => "number"},
                        "type" => %{"type" => "string"}
                      },
                      "required" => [
                        "type",
                        "source_contract",
                        "metric",
                        "operator",
                        "actual",
                        "threshold",
                        "status"
                      ],
                      "type" => "object"
                    },
                    "type" => "array"
                  }
                },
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
              "importable" => %{"const" => false, "type" => "boolean"},
              "policy_blocker" => %{"type" => ["object", "null"]},
              "review_only" => %{"const" => true, "type" => "boolean"},
              "score" => %{"type" => "number"},
              "status" => %{
                "enum" => [
                  "eligible",
                  "infeasible",
                  "policy_blocked",
                  "infeasible_and_policy_blocked"
                ],
                "type" => "string"
              }
            },
            "required" => [
              "branch_id",
              "score",
              "branch_score_term_identity",
              "status",
              "eligible",
              "hard_feasibility",
              "policy_blocker",
              "blocker_reasons",
              "review_only",
              "importable"
            ],
            "type" => "object"
          }
        ]
      }

    field :deterministic_ordering, :string,
      required: true,
      const: "eligible score descending then branch_id ascending"

    field :model_limits, list_of(:string), required: true
  end

  field :scheduler_handoff_manifest,
        nested(OrbitalDynamics.CampaignPlanner.CampaignStrategySpec.SchedulerHandoffManifest)

  # Cross-field and replay checks the declarations cannot express. Embedded artifacts validate
  # through their own contracts, so the checks tolerate invalid ones.
  def semantic_checks(artifact, _path),
    do: OrbitalDynamics.Contracts.CampaignStrategySpec.Checks.validate([], artifact)
end
