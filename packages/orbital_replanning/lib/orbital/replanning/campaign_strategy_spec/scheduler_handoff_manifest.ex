defmodule Orbital.Replanning.CampaignStrategySpec.SchedulerHandoffManifest do
  @moduledoc false

  use Orbital.Artifact.Spec, fragment: true

  field :schema_contract, :string,
    required: true,
    description: "Stable executable contract identifier",
    const: "scheduler_handoff_manifest.v2"

  field :schema_version, :integer,
    required: true,
    description: "Artifact schema version",
    const: 2

  field :model, :string, required: true, const: "artifact_only_scheduler_handoff_manifest"
  field :manifest_id, :stable_id, required: true

  field :source_artifact_type,
        enum([
          "campaign_plan.v2",
          "campaign_repair.v3",
          "campaign_strategy.v4",
          "candidate_refresh.v2",
          "proposed_contact.v2",
          "planned_activity.v2",
          "realized_activity.v1",
          "realized_state_snapshot.v2",
          "realized_activity.v2",
          "realized_state_snapshot.v3",
          "result_artifact.v2",
          "timeline_feedback_report.v2",
          "operational_timeline_report.v2",
          "contact_contention_report.v2",
          "contact_contention_resolution_report.v2",
          "command_window_report.v2",
          "station_calendar_report.v2",
          "station_reservation_report.v2",
          "link_capacity_report.v2",
          "contact_allocation_report.v2",
          "contact_allocation_capacity_pack_summary.v2",
          "contact_allocation_reservation_conflict_summary.v2",
          "resource_projection_report.v2",
          "resource_projection_flow_summary.v2",
          "contact_intent.v2",
          "contact_filter_report.v2",
          "candidate_rejection_report.v2",
          "provider_counteroffer_report.v2",
          "candidate_diff_report.v1",
          "invalidated_candidate.v1",
          "resource_filter_report.v2",
          "freshness_report.v1",
          "refresh_budget_report.v1",
          "constraint_report.v1",
          "objective_satisfaction_report.v1",
          "maneuver_recommendation.v1",
          "maneuver_execution_delta.v1",
          "maneuver_review_report.v2",
          "timeline_diff_report.v2",
          "timeline_diff_summary.v1",
          "timeline_dependency_impact_summary.v2",
          "timeline_publication_summary.v2",
          "timeline_activity_precondition_summary.v1",
          "timeline_activity_state.v2",
          "timeline_activity_status_state.v1",
          "timeline_activity_approval_state.v1",
          "timeline_activity_lifecycle_state.v2",
          "timeline_lifecycle_state_summary.v1",
          "timeline_preservation_report.v1",
          "timeline_preservation_status.v1",
          "timeline_integrity_report.v2",
          "timeline_transition_application_summary.v2",
          "timeline_transition_application_report.v2",
          "approval_requirement.v2",
          "policy_decision.v2",
          "branch_comparison_report.v1",
          "ranking_comparison_report.v1",
          "score_term_report.v1",
          "objective_tradeoff_report.v1",
          "pareto_frontier_report.v1",
          "schema_validation_report.v1",
          "schema_validation_batch_report.v1",
          "execution_report.v1",
          "operational_readiness_report.v2",
          "quality_gate_report.v2",
          "operator_review_package.v2"
        ]),
        required: true

  field :source_artifact_id, :stable_id, required: true
  field :row_count, :integer, required: true, min: 0
  field :ready_count, :integer, required: true, min: 0
  field :review_required_count, :integer, required: true, min: 0
  field :blocked_count, :integer, required: true, min: 0
  field :missing_import_count, :integer, required: true, min: 0

  field :rows, list_of(nested(Orbital.Replanning.CampaignStrategySpec.Rows)), required: true

  field :provenance, :map, required: true
  field :assumptions, :map, required: true
  field :analysis_gate_count, :integer, min: 0
  field :analysis_only_gate_ids, list_of(:stable_id)

  field :authority_context,
        nested(Orbital.Replanning.CampaignStrategySpec.AuthorityContext)

  field :authority_context_evaluation,
        nested(Orbital.Replanning.CampaignStrategySpec.AuthorityContextEvaluation)

  field :blocked_gate_count, :integer, min: 0
  field :blocked_gate_ids, list_of(:stable_id)

  field :scheduler_handoff_status_counts, map_of(integer(min: 0)),
    keys: ["invalid", "missing", "not_applicable", "present"]

  field :calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0))
  field :capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))

  field :capacity_pack_contact_ids_by_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :capacity_pack_deferred_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_required_capacity_fraction, :number, min: 0.0

  field :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_group_ids, list_of(:stable_id), schema: %{"uniqueItems" => true}

  field :capacity_pack_group_ids_by_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :capacity_pack_required_capacity_fraction, :number, min: 0.0
  field :capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0))
  field :capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0))
  field :capacity_pack_selected_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :capacity_pack_selected_required_capacity_fraction, :number, min: 0.0

  field :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_status_counts, map_of(integer(min: 0))
  field :earliest_station_reservation_expires_at_s, :number
  field :eligibility_status, :string
  field :gate_classification_counts, map_of(integer(min: 0))
  field :gate_count, :integer, min: 0
  field :gate_ids_by_classification, map_of(list_of(:stable_id))
  field :gate_ids_by_status, map_of(list_of(:stable_id))
  field :gate_status_counts, map_of(integer(min: 0))

  field :import_action_counts, map_of(integer(min: 0)),
    keys: [
      "import_proposed_contact",
      "import_strategy_recommendation",
      "review_strategy_branch_alternative",
      "record_realized_feedback",
      "review_realized_feedback",
      "review_operational_timeline",
      "review_contact_contention",
      "review_contact_contention_resolution",
      "review_command_window",
      "review_station_calendar",
      "review_station_reservation",
      "review_link_capacity",
      "review_contact_allocation",
      "review_contact_allocation_capacity_pack",
      "review_provider_reservation_request",
      "review_contact_intent",
      "review_candidate_rejection",
      "review_provider_counteroffer",
      "review_candidate_diff",
      "review_refresh_freshness",
      "review_refresh_budget",
      "review_constraint",
      "review_objective_satisfaction",
      "review_resource_projection",
      "review_contact_suppression",
      "review_resource_suppression",
      "review_maneuver",
      "review_timeline_diff",
      "review_timeline_dependency_impact",
      "review_timeline_publication",
      "review_timeline_precondition",
      "review_timeline_lifecycle_state",
      "review_timeline_preservation",
      "review_timeline_integrity",
      "review_approval_requirement",
      "review_policy_escalation",
      "review_timeline_protection",
      "review_warning",
      "review_risk",
      "review_strategy_recommendation",
      "review_strategy_tradeoff",
      "review_local_search",
      "review_score_term",
      "review_objective_tradeoff",
      "review_ranking_comparison",
      "review_pareto_frontier",
      "review_schema_validation",
      "review_execution",
      "review_operational_readiness",
      "review_quality_gate",
      "review_operator_row",
      "import_replacement_activity",
      "cancel_source_activity",
      "suppress_source_activity",
      "record_preserved_executed_activity",
      "record_preserved_activity",
      "review_plan_delta"
    ]

  field :import_classification, enum(["importable", "review_only", "analysis_only", "blocked"])

  field :import_status_counts, map_of(integer(min: 0)),
    keys: [
      "blocked_missing_scheduler_handoff",
      "not_applicable",
      "ready_for_import",
      "review_required_before_import"
    ]

  field :model_limits,
        list_of(
          enum([
            "does_not_write_scheduler",
            "does_not_approve_operator_actions",
            "does_not_resolve_schedule_conflicts",
            "review_rows_are_adapter_handoff_not_operator_approval"
          ])
        ),
        const: [
          "does_not_write_scheduler",
          "does_not_approve_operator_actions",
          "does_not_resolve_schedule_conflicts",
          "review_rows_are_adapter_handoff_not_operator_approval"
        ]

  field :passed_gate_count, :integer, min: 0
  field :passed_gate_ids, list_of(:stable_id)
  field :provider_reservation_candidate_contact_count, :integer, min: 0
  field :provider_reservation_no_request_contact_count, :integer, min: 0

  field :provider_reservation_no_request_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :provider_reservation_no_request_contact_ids_by_direction, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :provider_reservation_no_request_contact_ids_by_direction_and_ground_station_id,
        :json_term,
        schema: %{
          "additionalProperties" => %{
            "additionalProperties" => %{
              "items" => %{
                "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
                "type" => "string"
              },
              "type" => "array",
              "uniqueItems" => true
            },
            "type" => "object"
          },
          "type" => "object"
        }

  field :provider_reservation_request_contact_count, :integer, min: 0

  field :provider_reservation_request_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :provider_reservation_request_contact_ids_by_direction, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :provider_reservation_request_contact_ids_by_direction_and_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "additionalProperties" => %{
          "items" => %{
            "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
            "type" => "string"
          },
          "type" => "array",
          "uniqueItems" => true
        },
        "type" => "object"
      },
      "type" => "object"
    }

  field :provider_reservation_request_contact_ids_by_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :provider_reservation_request_contact_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "propertyNames" => %{"enum" => ["matched", "owner_matched"]},
      "type" => "object"
    }

  field :provider_reservation_request_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "propertyNames" => %{"enum" => ["matched", "owner_matched"]},
      "type" => "object"
    }

  field :provider_reservation_request_status_counts, map_of(integer(min: 0)),
    keys: ["clear", "request_ready", "review_required"]

  field :provider_reservation_review_contact_count, :integer, min: 0

  field :provider_reservation_review_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :provider_reservation_review_contact_ids_by_direction, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :provider_reservation_review_contact_ids_by_direction_and_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "additionalProperties" => %{
          "items" => %{
            "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
            "type" => "string"
          },
          "type" => "array",
          "uniqueItems" => true
        },
        "type" => "object"
      },
      "type" => "object"
    }

  field :provider_reservation_review_contact_ids_by_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :provider_reservation_review_contact_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "propertyNames" => %{"enum" => ["matched", "owner_matched", "overlap"]},
      "type" => "object"
    }

  field :provider_reservation_review_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "propertyNames" => %{"enum" => ["matched", "owner_matched", "overlap"]},
      "type" => "object"
    }

  field :quality_gate_row_ids_by_classification, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id))
  field :readiness_level, enum(["import_eligible", "operator_review", "analysis_only", "blocked"])
  field :reduced_capacity_deferred_contact_ids, list_of(:stable_id)
  field :reduced_capacity_pack_group_count, :integer
  field :reduced_capacity_pack_status_counts, map_of(integer(min: 0))
  field :reduced_capacity_packed_contact_ids, list_of(:stable_id)

  field :required_capacity_fraction_contact_ids_by_source, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :required_capacity_fraction_source_counts, map_of(integer(min: 0))
  field :reservation_conflict_contact_ids_by_direction, map_of(list_of(:stable_id))

  field :reservation_conflict_contact_ids_by_direction_and_ground_station_id,
        map_of(map_of(list_of(:stable_id)))

  field :resource_blocked_contact_ids_by_blocking_dimension, map_of(list_of(:stable_id))
  field :resource_blocked_contact_ids_by_spacecraft_id, map_of(list_of(:stable_id))
  field :resource_blocking_dimension_counts, map_of(integer(min: 0))
  field :review_gate_count, :integer, min: 0
  field :review_required_gate_ids, list_of(:stable_id)
  field :source_readiness_report_id, :stable_id
  field :source_review_action_counts, map_of(integer(min: 0))
  field :source_review_queue_counts, map_of(integer(min: 0))

  field :source_review_type_counts, map_of(integer(min: 0)),
    keys: [
      "contact_contention_recommendation",
      "contact_contention_review",
      "operational_timeline_review",
      "command_window_review",
      "station_calendar_review",
      "station_reservation_review",
      "link_capacity_review",
      "contact_allocation_review",
      "contact_allocation_capacity_pack_review",
      "contact_intent_review",
      "candidate_rejection_review",
      "provider_counteroffer_review",
      "candidate_diff_review",
      "freshness_review",
      "refresh_budget_review",
      "model_acceptance_review",
      "validation_safety_case_review",
      "contact_suppression",
      "realized_feedback",
      "timeline_diff_review",
      "timeline_dependency_impact_review",
      "timeline_publication_review",
      "timeline_activity_precondition_review",
      "timeline_lifecycle_state_review",
      "timeline_preservation_review",
      "timeline_integrity_review",
      "maneuver_review",
      "plan_delta_review",
      "timeline_protection",
      "approval_requirement",
      "policy_escalation",
      "resource_projection_review",
      "resource_suppression",
      "warning",
      "risk_explanation",
      "strategy_recommendation",
      "strategy_tradeoff",
      "local_search_review",
      "score_term_review",
      "objective_tradeoff_review",
      "ranking_comparison_review",
      "pareto_frontier_review",
      "constraint_review",
      "objective_satisfaction_review",
      "schema_validation_review",
      "execution_review",
      "operational_readiness_review",
      "quality_gate_review",
      "proposed_contact",
      "strategy_branch_comparison"
    ]

  field :station_pressure_contact_count, :integer, min: 0
  field :station_pressure_contact_counts_by_availability, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0))
  field :station_pressure_contact_counts_by_status, map_of(integer(min: 0))
  field :station_pressure_contact_ids, list_of(:stable_id), schema: %{"uniqueItems" => true}

  field :station_pressure_contact_ids_by_availability, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_direction, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_direction_and_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "additionalProperties" => %{
          "items" => %{
            "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
            "type" => "string"
          },
          "type" => "array",
          "uniqueItems" => true
        },
        "type" => "object"
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_ground_station_id, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_precedence_availability, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_precedence_rank, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_contact_ids_by_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_pressure_review_contact_count, :integer, min: 0

  field :station_pressure_review_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :station_reservation_contact_ids_by_expiration_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_contact_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_contact_ids_by_reserved_by, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_contact_ids_by_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_declared_expiration_contact_count, :integer, min: 0
  field :station_reservation_expiration_status_counts, map_of(integer(min: 0))
  field :station_reservation_expires_at_s, list_of(:number), schema: %{"uniqueItems" => true}
  field :station_reservation_ids, list_of(:stable_id), schema: %{"uniqueItems" => true}

  field :station_reservation_ids_by_expiration_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_ids_by_match_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_ids_by_reserved_by, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_ids_by_status, :json_term,
    schema: %{
      "additionalProperties" => %{
        "items" => %{
          "pattern" => Orbital.Artifact.StableIdValidation.pattern(),
          "type" => "string"
        },
        "type" => "array",
        "uniqueItems" => true
      },
      "type" => "object"
    }

  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :station_reservation_missing_expiration_contact_count, :integer, min: 0
  field :station_reservation_status_counts, map_of(integer(min: 0))
  field :station_reservation_statuses, list_of(:string), schema: %{"uniqueItems" => true}
  field :station_reserved_by_counts, map_of(integer(min: 0))
  field :station_reserved_bys, list_of(:string), schema: %{"uniqueItems" => true}
  field :status, enum(["passed", "review_required", "analysis_only", "blocked"])
end
