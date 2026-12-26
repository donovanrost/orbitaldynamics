defmodule Orbital.Replanning.OperatorReview.PackageSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "operator_review_package.v2",
    revision: 2,
    family: "operator_review_package",
    version: 2,
    nested_contracts: [
      "approval_requirement.v2",
      "strategy_recommendation.v2",
      "authority_context.v1"
    ]

  @rows_schema_path Path.join(__DIR__, "rows.schema.json")
  @external_resource @rows_schema_path
  @rows_schema @rows_schema_path |> Orbital.Artifact.Patterns.read_schema!()

  schema_contract_field()
  field :model, :string, required: true, const: "artifact_only_operator_review_package"

  field :source_artifact_type,
        enum({Orbital.Review.OperatorReview, :capabilities, [], :source_artifact_types}),
        required: true

  field :source_artifact_id, :stable_id, required: true
  field :review_count, :integer, required: true, min: 0
  field :approval_requirement_count, :integer, required: true, min: 0
  field :contention_recommendation_count, :integer, required: true, min: 0
  field :realized_feedback_count, :integer, required: true, min: 0
  field :warning_count, :integer, required: true, min: 0
  field :risk_count, :integer, required: true, min: 0
  field :recommendation_count, :integer, required: true, min: 0
  field :rows, :list, required: true, schema: @rows_schema
  field :provenance, :map, required: true
  field :assumptions, :map, required: true
  field :eligibility_status, :string

  field :authority_context, :object, closed: true do
    field :schema_contract, :string, required: true, const: "authority_context.v1"

    field :authority_context_id, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.sha256("authority_context:")

    field :authority_source, :string, required: true, min: 1
    field :source_revision, :string, required: true, min: 1

    field :effective_from, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}

    field :valid_until, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}

    field :evaluation_time, :string,
      required: true,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}
  end

  field :authority_context_evaluation, :object do
    field :mode, enum(["explicit", "missing", "invalid"]), required: true
    field :eligibility_status, enum(["eligible", "non_eligible"]), required: true
    field :outcome, enum(["policy_evaluation_allowed", "blocked_by_policy"]), required: true

    field :reason_code,
          enum([
            "authority_context_valid",
            "ambiguous_authority_context_options",
            "invalid_authority_context_options",
            "missing_authority_context_mode",
            "invalid_authority_context_mode",
            "missing_authority_context",
            "malformed_authority_context",
            "authority_context_not_yet_effective",
            "stale_authority_context"
          ]),
          required: true

    field :reason, :string, required: true, min: 1

    field :provenance, :object, required: true do
      field :input_source, :string, required: true, const: "caller_supplied"
      field :validation, :string, required: true, const: "deterministic_no_wall_clock"
      field :operation, enum(["constructor", "policy_boundary"]), required: true
      field :authority_context_mode_supplied, :boolean, required: true
      field :authority_context_supplied, :boolean, required: true
      field :provided_authority_context, :map
      field :provided_authority_context_mode, :map
      field :provided_options, :map
    end

    field :authority_context_id, :string,
      pattern: Orbital.Artifact.Patterns.sha256("authority_context:")

    field :authority_source, :string, min: 1

    field :evaluation_time, :string,
      pattern: Orbital.Artifact.Patterns.utc_suffix(),
      schema: %{"format" => "date-time"}

    field :source_revision, :string, min: 1
    field :validation_errors, list_of(:map)
  end

  field :plan_delta_count, :integer, min: 0
  field :timeline_protection_count, :integer, min: 0
  field :policy_escalation_count, :integer, min: 0
  field :contact_suppression_count, :integer, min: 0
  field :resource_projection_review_count, :integer, min: 0
  field :command_window_count, :integer, min: 0
  field :station_calendar_review_count, :integer, min: 0
  field :station_reservation_review_count, :integer, min: 0
  field :link_capacity_review_count, :integer, min: 0
  field :contention_review_count, :integer, min: 0
  field :resource_suppression_count, :integer, min: 0
  field :contact_allocation_review_count, :integer, min: 0
  field :contact_allocation_capacity_pack_review_count, :integer, min: 0
  field :contact_intent_review_count, :integer, min: 0
  field :candidate_rejection_review_count, :integer, min: 0
  field :provider_counteroffer_review_count, :integer, min: 0
  field :candidate_diff_review_count, :integer, min: 0
  field :freshness_review_count, :integer, min: 0
  field :refresh_budget_review_count, :integer, min: 0
  field :model_acceptance_review_count, :integer, min: 0
  field :validation_safety_case_review_count, :integer, min: 0
  field :timeline_diff_count, :integer, min: 0
  field :maneuver_review_count, :integer, min: 0
  field :score_term_review_count, :integer, min: 0
  field :objective_tradeoff_review_count, :integer, min: 0
  field :constraint_review_count, :integer, min: 0
  field :objective_satisfaction_review_count, :integer, min: 0
  field :schema_validation_review_count, :integer, min: 0
  field :execution_review_count, :integer, min: 0
  field :operational_timeline_count, :integer, min: 0
  field :pareto_frontier_count, :integer, min: 0
  field :tradeoff_count, :integer, min: 0
  field :ranking_comparison_count, :integer, min: 0
  field :operational_readiness_review_count, :integer, min: 0
  field :quality_gate_review_count, :integer, min: 0

  field :model_limits,
        list_of(enum({Orbital.Review.OperatorReview, :capabilities, [], :known_limits})),
        const: {:source, {Orbital.Review.OperatorReview, :capabilities, [], :known_limits}},
        const_message: "must match operator review package model limits"

  field :review_type_counts, map_of(integer(min: 0)),
    keys: {Orbital.Review.OperatorReview, :capabilities, [], :review_types}

  field :review_queue_counts, map_of(integer(min: 0))
  field :approval_status_counts, map_of(integer(min: 0))
  field :required_operator_action_counts, map_of(integer(min: 0))

  field :scheduler_handoff_status_counts, map_of(integer(min: 0)),
    keys: {Orbital.Review.OperatorReview, :capabilities, [], :scheduler_handoff_statuses}

  field :source_scheduler_handoff_status_counts, map_of(integer(min: 0)),
    keys: {Orbital.Review.OperatorReview, :capabilities, [], :scheduler_handoff_statuses}

  field :replacement_scheduler_handoff_status_counts, map_of(integer(min: 0)),
    keys: {Orbital.Review.OperatorReview, :capabilities, [], :scheduler_handoff_statuses}

  field :source_readiness_report_id, :stable_id

  field :readiness_level,
        enum({Orbital.Review.OperationalReadiness, :capabilities, [], :readiness_levels})

  field :import_classification,
        enum({Orbital.Review.OperationalReadiness, :capabilities, [], :import_classifications})

  field :status, enum({Orbital.Review.OperationalReadiness, :capabilities, [], :gate_statuses})
  field :gate_count, :integer, min: 0
  field :passed_gate_count, :integer, min: 0
  field :review_gate_count, :integer, min: 0
  field :analysis_gate_count, :integer, min: 0
  field :blocked_gate_count, :integer, min: 0
  field :gate_status_counts, map_of(integer(min: 0))
  field :gate_classification_counts, map_of(integer(min: 0))
  field :gate_ids_by_status, map_of(list_of(:stable_id))
  field :gate_ids_by_classification, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_status, map_of(list_of(:stable_id))
  field :quality_gate_row_ids_by_classification, map_of(list_of(:stable_id))
  field :passed_gate_ids, list_of(:stable_id)
  field :review_required_gate_ids, list_of(:stable_id)
  field :analysis_only_gate_ids, list_of(:stable_id)
  field :blocked_gate_ids, list_of(:stable_id)
  field :calendar_entry_trust_boundary_status_counts, map_of(integer(min: 0))
  field :station_reservation_ids, list_of(:stable_id), schema: %{"uniqueItems" => true}
  field :station_reservation_expiration_status_counts, map_of(integer(min: 0))
  field :station_reservation_declared_expiration_contact_count, :integer, min: 0
  field :station_reservation_missing_expiration_contact_count, :integer, min: 0
  field :station_reservation_expires_at_s, list_of(:number), schema: %{"uniqueItems" => true}
  field :earliest_station_reservation_expires_at_s, :number
  field :station_pressure_contact_count, :integer, min: 0
  field :station_pressure_contact_ids, list_of(:stable_id), schema: %{"uniqueItems" => true}
  field :station_pressure_review_contact_count, :integer, min: 0

  field :station_pressure_review_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :station_pressure_contact_counts_by_ground_station_id, map_of(integer(min: 0))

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

  field :station_pressure_contact_counts_by_availability, map_of(integer(min: 0))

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

  field :station_pressure_contact_counts_by_precedence_availability, map_of(integer(min: 0))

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

  field :station_pressure_contact_counts_by_precedence_rank, map_of(integer(min: 0))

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

  field :station_pressure_contact_counts_by_status, map_of(integer(min: 0))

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

  field :capacity_pack_required_capacity_fraction, :number, min: 0.0
  field :capacity_pack_selected_required_capacity_fraction, :number, min: 0.0
  field :capacity_pack_deferred_required_capacity_fraction, :number, min: 0.0
  field :capacity_pack_required_capacity_fraction_by_status, map_of(number(min: 0.0))
  field :capacity_pack_required_capacity_fraction_by_ground_station_id, map_of(number(min: 0.0))

  field :capacity_pack_selected_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_deferred_required_capacity_fraction_by_ground_station_id,
        map_of(number(min: 0.0))

  field :capacity_pack_status_counts, map_of(integer(min: 0))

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

  field :capacity_pack_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :capacity_pack_selected_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :capacity_pack_deferred_contact_ids_by_ground_station_id, map_of(list_of(:stable_id))
  field :required_capacity_fraction_source_counts, map_of(integer(min: 0))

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

  field :provider_reservation_candidate_contact_count, :integer, min: 0
  field :provider_reservation_request_contact_count, :integer, min: 0
  field :provider_reservation_review_contact_count, :integer, min: 0
  field :provider_reservation_no_request_contact_count, :integer, min: 0

  field :provider_reservation_request_status_counts, map_of(integer(min: 0)),
    keys: ["clear", "request_ready", "review_required"]

  field :provider_reservation_request_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :provider_reservation_review_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

  field :provider_reservation_no_request_contact_ids, list_of(:stable_id),
    schema: %{"uniqueItems" => true}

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

  field :reservation_conflict_contact_ids_by_direction, map_of(list_of(:stable_id))

  field :reservation_conflict_contact_ids_by_direction_and_ground_station_id,
        map_of(map_of(list_of(:stable_id)))

  field :reduced_capacity_pack_group_count, :integer
  field :reduced_capacity_pack_status_counts, map_of(integer(min: 0))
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

  field :reduced_capacity_packed_contact_ids, list_of(:stable_id)
  field :reduced_capacity_deferred_contact_ids, list_of(:stable_id)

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

  field :station_reserved_bys, list_of(:string), schema: %{"uniqueItems" => true}
  field :station_reservation_statuses, list_of(:string), schema: %{"uniqueItems" => true}
  field :station_reservation_match_status_counts, map_of(integer(min: 0))
  field :station_reservation_status_counts, map_of(integer(min: 0))
  field :station_reserved_by_counts, map_of(integer(min: 0))

  # Cross-field and replay checks the declarations above cannot express.
  def semantic_checks(artifact, path),
    do:
      Orbital.Replanning.OperatorReview.PackageSpec.Checks.validate_package_semantics(
        [],
        path,
        artifact
      )
end
