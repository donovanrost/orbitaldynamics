defmodule Orbital.Campaign.Contracts.CampaignPlanSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_plan.v2",
    revision: 2,
    family: "campaign_plan",
    version: 2,
    semantic_checks: :after_own_primitives,
    nested_contracts: [
      "planned_activity.v2",
      "proposed_contact.v2",
      "optimizer_contract.v1",
      "score_term_report.v1",
      "objective_tradeoff_report.v1",
      "constraint_report.v1",
      "contact_allocation_report.v2",
      "scheduler_handoff_manifest.v2",
      "command_window_report.v2",
      "link_capacity_report.v2",
      "contact_filter_report.v2",
      "station_calendar_report.v2",
      "contact_contention_report.v2",
      "contact_contention_resolution_report.v2",
      "resource_filter_report.v2",
      "resource_projection_report.v2",
      "resource_projection_flow_summary.v2",
      "timeline_activity_precondition_summary.v1",
      "timeline_integrity_report.v2",
      "objective_satisfaction_report.v1",
      "operational_timeline_report.v2",
      "operator_review_package.v2",
      "campaign_plan_search_trace.v1",
      "operational_readiness_report.v2",
      "quality_gate_report.v2"
    ]

  schema_version_field()
  field :generated_at, :string, required: true, schema: %{"format" => "date-time"}
  field :planner, :string, required: true
  field :plan_id, :stable_id, required: true
  field :study_id, :stable_id, required: true

  field :planning_horizon, nested(Orbital.Campaign.Contracts.CampaignPlanSpec.PlanningHorizon),
    required: true

  field :activities, list_of(nested(Orbital.Campaign.Contracts.CampaignPlanSpec.Activities)),
    required: true

  field :proposed_contacts, list_of(:object), required: true do
    field :id, :stable_id, required: true
    field :type, :string, required: true, const: "downlink"
    field :scenario_id, :stable_id, required: true
    field :ground_station_id, :stable_id, required: true
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :direction, enum(["downlink", "uplink", "command", "tracking"]), required: true
    field :estimated_throughput_mb, :number, required: true

    field :source_window, nested(Orbital.Campaign.Contracts.CampaignPlanSpec.SourceWindow2),
      required: true

    field :scheduler_handoff, :object, required: true do
      field :external_id, :stable_id, required: true
      field :activity_type, :string, required: true
      field :schema_contract, :string, const: "proposed_contact.v2"
    end

    field :duration_s, :number
    field :schedule_conflict_status, :string
    field :score, :number
    field :score_terms, :map, schema: %{"additionalProperties" => true}
    field :source_window_id, :stable_id
    field :station_availability, :string
    field :station_calendar_directions, list_of(:string)
    field :station_calendar_entry_id, :string
    field :station_calendar_status, :string
    field :station_capacity_fraction, :number
    field :station_contention_status, :string
    field :station_reservation_expires_at_s, :number
    field :station_reservation_id, :stable_id
    field :station_reservation_status, :string
    field :station_reserved_by, :string
    field :throughput_model, :map, schema: %{"additionalProperties" => true}
  end

  field :contact_intents,
        list_of(nested(Orbital.Campaign.Contracts.CampaignPlanSpec.ContactIntents)),
        required: true

  field :candidate_activities,
        list_of(nested(Orbital.Campaign.Contracts.CampaignPlanSpec.Activities)), required: true

  field :ranked_timelines,
        list_of(nested(Orbital.Campaign.Contracts.CampaignPlanSpec.RankedTimelines)),
        required: true

  field :warnings, list_of(string(pattern: Orbital.Artifact.Patterns.nonblank(), min: 1)),
    required: true,
    schema: %{"uniqueItems" => true}

  field :assumptions, :object, required: true do
    field :activity_builder, :string,
      required: true,
      const: "windows_to_observe_and_downlink_candidates"

    field :timeline_selector, :string,
      required: true,
      const: "per_spacecraft_greedy_non_overlapping"

    field :resource_filter, :string,
      required: true,
      const: "resource_summary_availability_and_margin_filter"

    field :contact_filter, :string,
      required: true,
      const: "ground_network_availability_filter_before_ranking"

    field :scheduler_handoff_integration, :string,
      required: true,
      const: "artifact_only_no_api_or_database_writes"

    field :constraints, :map, required: true
    field :scoring_policy, :map, required: true
  end

  field :provenance, :object, required: true do
    field :run_id, :string, required: true, min: 1, nullable: true

    field :manifest, :object, required: true, nullable: true do
      field :path, :string, min: 1, nullable: true
      field :sha256, :string, pattern: Orbital.Artifact.Patterns.sha256(), nullable: true
    end

    field :git_revision, :string, required: true, min: 1, nullable: true
    field :propagator, :string, required: true, min: 1, nullable: true
    field :propagator_opts, :map, required: true, nullable: true
  end

  field :ranking_explanation, :object, required: true do
    field :objective, :string, required: true
    field :formula, :string, required: true
    field :policy, :map, required: true, schema: %{"additionalProperties" => true}
  end

  field :optimizer_contract, contract("optimizer_contract.v1")
  field :score_term_report, contract("score_term_report.v1")
  field :objective_tradeoff_report, contract("objective_tradeoff_report.v1")
  field :constraint_report, contract("constraint_report.v1")
  field :contact_allocation_report, contract("contact_allocation_report.v2")
  field :scheduler_handoff_manifest, contract("scheduler_handoff_manifest.v2")
  field :command_window_report, contract("command_window_report.v2")
  field :link_capacity_report, contract("link_capacity_report.v2")
  field :contact_filter_report, contract("contact_filter_report.v2")
  field :station_calendar_report, contract("station_calendar_report.v2")

  field :target_commitments, list_of(:object) do
    field :target_id, :stable_id, required: true
    field :candidate_activity_count, :integer, required: true, min: 0
    field :candidate_duration_s, :number, required: true, min: 0.0
    field :selected_activity_count, :integer, required: true, min: 0
    field :selected_duration_s, :number, required: true, min: 0.0

    field :selected_activity_ids, list_of(:stable_id),
      required: true,
      schema: %{"uniqueItems" => true}

    field :status, enum(["selected", "candidate_available", "no_candidate_window"]),
      required: true

    field :priority, :json_term, schema: %{"type" => ["number", "string"]}
  end

  field :contact_contention_report, contract("contact_contention_report.v2")
  field :contact_contention_resolution_report, contract("contact_contention_resolution_report.v2")
  field :resource_filter_report, contract("resource_filter_report.v2")
  field :resource_projection_report, contract("resource_projection_report.v2")
  field :resource_projection_flow_summary, contract("resource_projection_flow_summary.v2")
  field :timeline_activity_precondition_summaries, :list
  field :timeline_integrity_report, contract("timeline_integrity_report.v2")
  field :objective_satisfaction_report, contract("objective_satisfaction_report.v1")
  field :operational_timeline_report, contract("operational_timeline_report.v2")
  field :operator_review_package, contract("operator_review_package.v2")

  field :optimizer_search_trace, :object do
    field :schema_contract, :string, required: true, const: "campaign_plan_search_trace.v1"
    field :id, :stable_id, required: true
    field :plan_id, :stable_id, required: true
    field :status, enum(["selected_plan", "no_selected_plan"]), required: true

    field :selection_contract, :string,
      required: true,
      const: "v1_outer_local_search_inner_greedy"

    field :objective, :string,
      required: true,
      const: "maximize first ranked timeline aggregate score"

    field :objective_direction, :string, required: true, const: "maximize"

    field :base_scoring_policy,
          nested(Orbital.Campaign.Contracts.CampaignPlanSpec.BaseScoringPolicy), required: true

    field :selected_scoring_policy,
          nested(Orbital.Campaign.Contracts.CampaignPlanSpec.BaseScoringPolicy),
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
          nested(Orbital.Campaign.Contracts.CampaignPlanSpec.SelectedAlternative),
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
            nested(Orbital.Campaign.Contracts.CampaignPlanSpec.BaseScoringPolicy), required: true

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
            list_of(nested(Orbital.Campaign.Contracts.CampaignPlanSpec.SelectedAlternative)),
            required: true,
            min: 1

      field :rejected_moves, list_of(:map), required: true
      field :neighborhood, :map, required: true
      field :deterministic_ordering, list_of(:string), required: true
      field :model_limits, list_of(:string), required: true
      field :assumptions, :map, required: true
    end
  end

  field :operational_readiness_report, contract("operational_readiness_report.v2")
  field :quality_gate_report, contract("quality_gate_report.v2")

  # Cross-field, replay and identity checks the declarations cannot express. Embedded
  # artifacts validate through their own contracts, so the checks tolerate invalid ones.
  def semantic_checks(artifact, _path),
    do: Orbital.Campaign.Contracts.CampaignPlanSpec.Checks.validate([], artifact)
end
