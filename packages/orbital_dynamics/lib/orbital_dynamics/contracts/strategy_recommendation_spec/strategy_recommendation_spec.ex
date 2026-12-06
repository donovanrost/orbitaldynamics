defmodule OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "strategy_recommendation.v2",
    family: "strategy_recommendation",
    version: 2,
    nested_contracts: ["approval_requirement.v2", "authority_context.v1"]

  schema_contract_field()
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
          list_of(
            nested(
              OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.BranchSourceWindowBounds
            )
          )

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
    field :classification, enum({Orbital.Governance.Policy, :capabilities, [], :classifications})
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

  field :risks_remaining, list_of(:object), required: true, nullable: true do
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
    field :trust_boundaries, list_of(:string)
    field :trust_boundary, :string
    field :value, :number
  end

  field :requires_approval,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.RequiresApproval)
        ),
        required: true

  field :status, :string
  field :eligibility_status, :string

  field :authority_context, :object, closed: true do
    field :schema_contract, :string, required: true, const: "authority_context.v1"

    field :authority_context_id, :string,
      required: true,
      pattern: "^authority_context:[0-9a-f]{64}$"

    field :authority_source, :string, required: true, min: 1
    field :source_revision, :string, required: true, min: 1

    field :effective_from, :string,
      required: true,
      pattern: "Z$",
      schema: %{"format" => "date-time"}

    field :valid_until, :string, required: true, pattern: "Z$", schema: %{"format" => "date-time"}

    field :evaluation_time, :string,
      required: true,
      pattern: "Z$",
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

    field :authority_context_id, :string, pattern: "^authority_context:[0-9a-f]{64}$"
    field :authority_source, :string, min: 1
    field :evaluation_time, :string, pattern: "Z$", schema: %{"format" => "date-time"}
    field :source_revision, :string, min: 1
    field :validation_errors, list_of(:map)
  end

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

    field :hard_feasibility, :object, required: true, closed: true do
      field :schema_contract, :string, required: true, const: "candidate_feasibility.v1"
      field :mode, :string, required: true, const: "hard"
      field :alternative_id, :stable_id, required: true
      field :parameter_revision, :stable_id, required: true, nullable: true

      field :parameter_content_identity, :json_term,
        required: true,
        schema: %{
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
        }

      field :source_evidence_registry_id, :stable_id, required: true
      field :spacecraft_id, :stable_id, required: true, nullable: true
      field :status, enum(["feasible", "infeasible"]), required: true
      field :eligible, :boolean, required: true

      field :evidence_bindings, :object, required: true, closed: true do
        field :resource_state_trace, :json_term,
          required: true,
          schema: %{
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

        field :downlink_link_budget, :json_term,
          required: true,
          schema: %{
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
      end

      field :threshold_evaluations,
            list_of(
              nested(
                OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.ThresholdEvaluations
              )
            ),
            required: true

      field :blocker_reasons, list_of(:string), required: true

      field :blockers,
            list_of(nested(OrbitalDynamics.CampaignPlanner.StrategyRecommendationSpec.Blockers)),
            required: true

      field :model_limits,
            list_of(
              enum([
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
              ])
            ),
            required: true
    end

    field :policy_blocker, :map, required: true, nullable: true
    field :blocker_reasons, list_of(:string), required: true
    field :review_only, :boolean, required: true, const: true
    field :importable, :boolean, required: true, const: false
  end

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field and replay checks still live in
  # the hand-written validator. Primitive field checks are derived above and run first, so this
  # only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do:
      OrbitalDynamics.Contracts.CampaignArtifactValidation.validate_recommendation(
        [],
        path,
        artifact
      )
end
