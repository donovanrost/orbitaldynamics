defmodule OrbitalDynamics.CampaignPlanner.CampaignRepairSpec do
  @moduledoc false

  use Orbital.Artifact.Spec,
    contract: "campaign_repair.v3",
    family: "campaign_repair",
    version: 3,
    semantic_checks: :after_own_primitives,
    nested_contracts: [
      "planned_activity.v2",
      "plan_delta.v2",
      "approval_requirement.v2",
      "operational_timeline_report.v2",
      "timeline_transition_application_report.v2",
      "command_window_report.v2",
      "maneuver_review_report.v2",
      "operator_review_package.v2",
      "scheduler_handoff_manifest.v2",
      "operational_readiness_report.v2",
      "operational_import_eligibility_summary.v2",
      "operational_readiness_gate_summary.v2",
      "operational_execution_boundary_summary.v2",
      "operational_quality_gate_summary.v2",
      "operational_quality_gate_unavailable_resource_summary.v2",
      "operational_quality_gate_operator_training_summary.v2",
      "operational_quality_gate_schema_validation_summary.v2",
      "operational_quality_gate_import_readiness_summary.v2",
      "quality_gate_report.v2",
      "contact_intent.v2",
      "contact_intent_summary.v2",
      "realized_state_snapshot.v2",
      "resource_summary.v1",
      "candidate_diff_report.v1",
      "source_window_lineage.v1",
      "freshness_report.v1",
      "refresh_budget_report.v1",
      "station_calendar_provider.v1",
      "station_calendar_report.v2",
      "station_calendar_precedence_summary.v2",
      "station_reservation_report.v2",
      "station_reservation_review_summary.v2",
      "station_reservation_hold_import_readiness_summary.v2",
      "station_reservation_hold_summary.v2",
      "contact_allocation_summary.v2",
      "contact_allocation_station_pressure_summary.v2",
      "contact_allocation_reservation_conflict_summary.v2",
      "contact_allocation_capacity_pack_summary.v2",
      "contact_allocation_provider_reservation_request_summary.v2",
      "contact_filter_report.v2",
      "resource_filter_report.v2",
      "resource_filter_summary.v2",
      "resource_projection_report.v2",
      "resource_projection_flow_summary.v2",
      "timeline_feedback_report.v2",
      "timeline_diff_report.v2",
      "timeline_diff_summary.v1",
      "timeline_integrity_report.v2",
      "timeline_dependency_impact_summary.v2",
      "timeline_lifecycle_state_summary.v1",
      "timeline_activity_precondition_summary.v1",
      "timeline_activity_state.v2",
      "timeline_activity_status_state.v1",
      "timeline_activity_approval_state.v1",
      "timeline_activity_lifecycle_state.v2",
      "timeline_preservation_status.v1",
      "timeline_publication_summary.v2",
      "timeline_preservation_report.v1",
      "timeline_transition_application_summary.v2",
      "schema_validation_report.v1",
      "schema_validation_batch_report.v1",
      "model_acceptance_report.v1",
      "validation_safety_case_summary.v2",
      "provider_counteroffer_report.v2",
      "provider_counteroffer_review_summary.v1",
      "provider_counteroffer_plan_impact_summary.v1",
      "provider_counteroffer_import_readiness_summary.v1",
      "objective_tradeoff_report.v1",
      "constraint_report.v1",
      "objective_satisfaction_report.v1",
      "contact_allocation_report.v2",
      "contact_contention_report.v2",
      "contact_contention_resolution_report.v2",
      "contact_contention_resolution_summary.v2",
      "score_term_report.v1",
      "link_capacity_report.v2",
      "link_capacity_summary.v2",
      "relay_data_path_summary.v1",
      "candidate_rejection_report.v2"
    ]

  # Shared with candidate_refresh.v2 (D2a/D2b will replace the verbatim schema with a spec).
  @source_reports_schema_path Application.app_dir(
                                :orbital_campaign,
                                "priv/schemas/candidate_refresh_source_reports.schema.json"
                              )
  @external_resource @source_reports_schema_path
  @source_reports_schema @source_reports_schema_path |> File.read!() |> JSON.decode!()

  schema_version_field()
  field :generated_at, :string, required: true
  field :planner, :string, required: true, const: "campaign_planner.v2"
  field :source_plan_id, :stable_id, required: true
  field :current_epoch_s, :number, required: true
  field :remaining_horizon, :map, required: true

  field :activities,
        list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.Activities)),
        required: true

  field :source_candidate_activities,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.SourceCandidateActivities)
        ),
        required: true

  field :deltas, list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.Deltas)),
    required: true

  field :approval_requirements,
        list_of(nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.ApprovalRequirements)),
        required: true

  field :approval_status,
        enum(["auto_approvable", "operator_review_required", "blocked_by_policy"]), required: true

  field :approval_policy, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.ApprovalPolicy),
    required: true

  field :policy_decision, nested(OrbitalDynamics.CampaignPlanner.SpecFragments.PolicyDecision),
    required: true

  field :warnings, list_of(:string), required: true
  field :realized_state_snapshot, :map, required: true
  field :repair_policy, :map, required: true
  field :scoring_policy, :map, required: true
  field :score, :number, required: true
  field :score_terms, map_of(:number), required: true
  field :assumptions, :map, required: true
  field :provenance, :map, required: true
  field :repair_metadata, :map, required: true
  field :study_id, :stable_id
  field :source_planner, :string
  field :change_summary, :map
  field :preserved_activities, :list
  field :approval_rule_matches, :list
  field :operational_timeline_report, contract("operational_timeline_report.v2")

  field :timeline_transition_application_report,
        nested(
          OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.TimelineTransitionApplicationReport
        )

  field :command_window_report, contract("command_window_report.v2")
  field :operator_review_package, contract("operator_review_package.v2")
  field :scheduler_handoff_manifest, contract("scheduler_handoff_manifest.v2")
  field :source_operational_readiness_report, :map
  field :source_operational_import_eligibility_summary, :map
  field :source_operational_readiness_gate_summary, :map
  field :source_operational_execution_boundary_summary, :map
  field :source_operational_quality_gate_summary, :map
  field :source_operational_quality_gate_unavailable_resource_summary, :map
  field :source_operational_quality_gate_operator_training_summary, :map
  field :source_operational_quality_gate_schema_validation_summary, :map
  field :source_operational_quality_gate_import_readiness_summary, :map
  field :source_quality_gate_report, :map
  field :source_contact_intents, :list
  field :source_contact_intent_summary, :map
  field :source_realized_state_snapshot, :map
  field :source_resource_summaries, :list

  field :source_suppressed_candidate_activities,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.SourceCandidateActivities)
        )

  field :source_candidate_diff_report, :map

  field :source_candidate_refresh_provenance, :object do
    field :run_input_sources, map_of(list_of(:string))
    field :source_reports, :json_term, schema: @source_reports_schema
  end

  field :source_candidate_refresh_assumptions, :map

  # Exported as the exact list (equal to candidate_refresh.v2 `model_limits`); the stale-list
  # check is the semantic `CandidateRefreshModelLimitContracts` call.
  field :source_candidate_refresh_model_limits, list_of(:string),
    schema: %{
      "const" => [
        "requires_precomputed_refreshed_event_results",
        "sampled_window_boundaries",
        "thin_resource_filter",
        "thin_ground_network_filter",
        "candidate_budget_is_deterministic_post_filter_selection",
        "artifact_only_no_schedule_mutation"
      ],
      "items" => %{
        "enum" => [
          "requires_precomputed_refreshed_event_results",
          "sampled_window_boundaries",
          "thin_resource_filter",
          "thin_ground_network_filter",
          "candidate_budget_is_deterministic_post_filter_selection",
          "artifact_only_no_schedule_mutation"
        ],
        "type" => "string"
      }
    }

  field :source_candidate_refresh_accepted_planning_state, :object do
    field :snapshot_id, :stable_id, required: true
    field :spacecraft_state_count, :integer, required: true, min: 0
    field :accepted_at, :string
    field :maneuver_execution_delta_count, :integer, min: 0
  end

  field :source_candidate_refresh_remaining_horizon, :object do
    field :starts_at_s, :number, required: true
    field :ends_at_s, :number, required: true
    field :output_step_s, :number, required: true, schema: %{"exclusiveMinimum" => 0}
    field :duration_s, :number, min: 0
    field :schema_contract, :string, const: "remaining_horizon.v1"
  end

  field :source_candidate_refresh_operational_feedback,
        nested(
          OrbitalDynamics.CampaignPlanner.SpecFragments.SourceCandidateRefreshOperationalFeedback
        ),
        message: "must be an object"

  field :source_candidate_refresh_warnings, list_of(:string)

  field :source_validation_records,
        list_of(
          nested(OrbitalDynamics.CampaignPlanner.CampaignRepairSpec.SourceValidationRecords)
        )

  field :source_refreshed_windows, :map
  field :source_window_lineage, :list
  field :source_freshness_report, :map
  field :source_refresh_budget_report, :map
  field :source_contact_allocation_report, :map
  field :source_contact_allocation_summary, :map
  field :source_contact_allocation_summaries, :list
  field :source_contact_allocation_station_pressure_summary, :map
  field :source_contact_allocation_station_pressure_summaries, :list
  field :source_contact_allocation_reservation_conflict_summary, :map
  field :source_contact_allocation_reservation_conflict_summaries, :list
  field :source_contact_allocation_capacity_pack_summary, :map
  field :source_contact_allocation_capacity_pack_summaries, :list
  field :source_contact_allocation_provider_reservation_request_summary, :map
  field :source_contact_allocation_provider_reservation_request_summaries, :list
  field :source_contact_contention_report, :map
  field :source_contact_contention_resolution_report, :map
  field :source_contact_contention_resolution_summary, :map
  field :source_link_capacity_report, :map
  field :source_link_capacity_summary, :map
  field :source_relay_data_path_summary, :map
  field :source_station_reservation_report, :map
  field :source_station_reservation_review_summary, :map
  field :source_station_reservation_hold_import_readiness_summary, :map
  field :source_station_reservation_hold_summary, :map
  field :source_constraint_report, :map
  field :source_objective_satisfaction_report, :map
  field :source_objective_tradeoff_report, :map
  field :source_score_term_report, :map
  field :source_timeline_diff_report, :map
  field :source_timeline_diff_summary, :map
  field :source_timeline_integrity_report, :map
  field :source_timeline_dependency_impact_summary, :map
  field :source_timeline_lifecycle_state_summary, :map
  field :source_timeline_activity_precondition_summaries, :list
  field :source_timeline_activity_lifecycle_states, :list
  field :source_timeline_activity_states, :list
  field :source_timeline_preservation_statuses, :list
  field :source_timeline_publication_summaries, :list
  field :source_timeline_preservation_report, :map
  field :source_timeline_transition_application_report, :map
  field :source_timeline_transition_application_summary, :map
  field :source_operational_timeline_report, :map
  field :source_command_window_report, :map
  field :source_maneuver_review_report, :map
  field :source_schema_validation_report, :map
  field :source_schema_validation_batch_report, :map
  field :source_model_acceptance_report, :map
  field :source_validation_safety_case_summary, :map
  field :source_provider_counteroffer_report, :map
  field :source_provider_counteroffer_review_summary, :map
  field :source_provider_counteroffer_plan_impact_summary, :map
  field :source_provider_counteroffer_import_readiness_summary, :map
  field :source_station_calendar_provider, :map
  field :source_station_calendar_report, :map
  field :source_station_calendar_precedence_summary, :map
  field :source_contact_filter_report, contract("contact_filter_report.v2")
  field :source_resource_filter_report, contract("resource_filter_report.v2")
  field :source_resource_filter_summary, contract("resource_filter_summary.v2")
  field :source_resource_projection_report, contract("resource_projection_report.v2")
  field :source_resource_projection_flow_summary, contract("resource_projection_flow_summary.v2")
  field :source_timeline_feedback_report, :map
  field :objective_tradeoff_report, :map
  field :constraint_report, :map
  field :contact_allocation_report, :map
  field :score_term_report, :map
  field :link_capacity_report, :map
  field :source_candidate_rejection_report, :map

  # Cross-field and replay checks the declarations cannot express. Embedded artifacts validate
  # through their own contracts, so the checks tolerate invalid ones.
  def semantic_checks(artifact, _path),
    do: OrbitalDynamics.Contracts.CampaignRepairSpec.Checks.validate([], artifact)
end
