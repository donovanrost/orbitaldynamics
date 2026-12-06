defmodule Orbital.Replanning.Contracts.CampaignRepairSpec.Checks do
  @moduledoc """
  Cross-field and replay checks of `campaign_repair.v3` beyond the shapes the spec derives.
  Embedded artifacts declared as `contract/1` fields are validated by their own contracts.
  """

  alias Orbital.Replanning.Contracts.{
    CampaignRepairApprovalDecisionContracts,
    CampaignRepairApprovalHandoffContracts,
    CampaignRepairApprovalRequirementActivityContracts,
    CampaignRepairSchedulerHandoffContracts,
    CampaignRepairCandidateDiffHandoffContracts,
    CampaignRepairCandidateDiffRankingContracts,
    CampaignRepairCandidatePoolContracts,
    CampaignRepairCandidateRejectionHandoffContracts,
    CampaignRepairCandidateRejectionRankingContracts,
    CampaignRepairCandidateValueContracts,
    CampaignRepairCommandWindowContracts,
    CampaignRepairCommandWindowHandoffContracts,
    CampaignRepairConstraintContracts,
    CampaignRepairConstraintHandoffContracts,
    CampaignRepairContactAllocationCapacityPackHandoffContracts,
    CampaignRepairContactAllocationContracts,
    CampaignRepairContactAllocationHandoffContracts,
    CampaignRepairContactContentionReportHandoffContracts,
    CampaignRepairContactContentionResolutionPressureContracts,
    CampaignRepairContactContentionResolutionReportHandoffContracts,
    CampaignRepairContactContentionResolutionSummaryHandoffContracts,
    CampaignRepairContactFilterHandoffContracts,
    CampaignRepairContactIntentHandoffContracts,
    CampaignRepairContactIntentPressureContracts,
    CampaignRepairContactIntentSummaryHandoffContracts,
    CampaignRepairFreshnessHandoffContracts,
    CampaignRepairGeneratedConstraintHandoffContracts,
    CampaignRepairLinkCapacityHandoffContracts,
    CampaignRepairLinkCapacityPressureContracts,
    CampaignRepairManeuverReviewHandoffContracts,
    CampaignRepairObjectiveSatisfactionHandoffContracts,
    CampaignRepairObjectiveTradeoffHandoffContracts,
    CampaignRepairOperationalReadinessHandoffContracts,
    CampaignRepairOperationalTimelineHandoffContracts,
    CampaignRepairPlanDeltaHandoffContracts,
    CampaignRepairProducedSurfaceContracts,
    CampaignRepairProvenanceHandoffContracts,
    CampaignRepairQualityGateHandoffContracts,
    CampaignRepairReadinessSourceContracts,
    CampaignRepairRealizedFeedbackHandoffContracts,
    CampaignRepairRealizedStateSnapshotHandoffContracts,
    CampaignRepairRefreshBudgetHandoffContracts,
    CampaignRepairReplacementCompletenessContracts,
    CampaignRepairReplacementEligibilityContracts,
    CampaignRepairReplacementRankingContracts,
    CampaignRepairResourceFilterHandoffContracts,
    CampaignRepairResourceFilterSummaryHandoffContracts,
    CampaignRepairResourcePressureContracts,
    CampaignRepairResourceProjectionHandoffContracts,
    CampaignRepairScheduleRankingContracts,
    CampaignRepairScoreContracts,
    CampaignRepairScoreTermHandoffContracts,
    CampaignRepairSourceModelAcceptanceHandoffContracts,
    CampaignRepairSourceObjectiveTradeoffHandoffContracts,
    CampaignRepairSourceOperationalExecutionBoundaryHandoffContracts,
    CampaignRepairSourceOperationalImportEligibilityHandoffContracts,
    CampaignRepairSourceOperationalQualityGateHandoffContracts,
    CampaignRepairSourceOperationalQualityGateImportReadinessHandoffContracts,
    CampaignRepairSourceOperationalQualityGateOperatorTrainingHandoffContracts,
    CampaignRepairSourceOperationalQualityGateSchemaValidationHandoffContracts,
    CampaignRepairSourceOperationalQualityGateUnavailableResourceHandoffContracts,
    CampaignRepairSourceOperationalReadinessGateHandoffContracts,
    CampaignRepairSourceOperationalTimelineHandoffContracts,
    CampaignRepairSourceProviderCounterofferHandoffContracts,
    CampaignRepairSourceResourceProjectionFlowSummaryHandoffContracts,
    CampaignRepairSourceSchemaValidationBatchHandoffContracts,
    CampaignRepairSourceSchemaValidationReportHandoffContracts,
    CampaignRepairSourceScoreTermHandoffContracts,
    CampaignRepairSourceTimelineActivityLifecycleStateHandoffContracts,
    CampaignRepairSourceTimelineActivityPreconditionHandoffContracts,
    CampaignRepairSourceTimelineActivityStateHandoffContracts,
    CampaignRepairSourceTimelineDependencyImpactHandoffContracts,
    CampaignRepairSourceTimelineDiffHandoffContracts,
    CampaignRepairSourceTimelineDiffSummaryHandoffContracts,
    CampaignRepairSourceTimelineIntegrityHandoffContracts,
    CampaignRepairSourceTimelineLifecycleStateSummaryHandoffContracts,
    CampaignRepairSourceTimelinePreservationReportHandoffContracts,
    CampaignRepairSourceTimelinePreservationStatusHandoffContracts,
    CampaignRepairSourceTimelinePublicationSummaryHandoffContracts,
    CampaignRepairSourceTimelineTransitionApplicationReportHandoffContracts,
    CampaignRepairSourceTimelineTransitionApplicationSummaryHandoffContracts,
    CampaignRepairSourceValidationSafetyCaseHandoffContracts,
    CampaignRepairStationCalendarHandoffContracts,
    CampaignRepairStationCalendarPrecedenceSummaryHandoffContracts,
    CampaignRepairStationPressureContracts,
    CampaignRepairStationReservationHandoffContracts,
    CampaignRepairStationReservationHoldImportReadinessSummaryHandoffContracts,
    CampaignRepairStationReservationHoldSummaryHandoffContracts,
    CampaignRepairStationReservationReviewSummaryHandoffContracts,
    CampaignRepairTimelineTransitionContracts,
    CampaignRepairTimelineTransitionHandoffContracts,
    CampaignRepairWarningHandoffContracts
  }

  @timeline_protection_fields [
    "preserved_locked_or_approved_count",
    "preserved_executed_count",
    "changed_locked_or_approved_count",
    "changed_executed_count",
    "preserved_locked_or_approved_activity_ids",
    "preserved_executed_activity_ids",
    "changed_locked_or_approved_activity_ids",
    "changed_executed_activity_ids"
  ]

  # Steps of `validate/2` that follow one of three shapes, in declaration order:
  #   {:artifact, Module}          Module.validate(issues, artifact)
  #   {:field, field, Module, fun} Module.fun(issues, "$." <> field, artifact[field])
  #   {:value, field, Module, fun} Module.fun(issues, artifact[field])
  @declared_checks [
    {:field, "source_realized_state_snapshot", Orbital.Campaign.Contracts.RealizedStateValidation,
     :validate_optional_snapshot},
    {:artifact, CampaignRepairCandidatePoolContracts},
    {:artifact, CampaignRepairProducedSurfaceContracts},
    {:field, "source_contact_intent_summary", Orbital.Campaign.Contracts.ContactIntentValidation,
     :validate_optional_summary},
    {:field, "source_timeline_feedback_report",
     Orbital.Replanning.TimelineFeedback.ReportSpec.Checks, :validate_optional},
    {:field, "source_timeline_diff_report", Orbital.Review.Contracts.TimelineArtifactValidation,
     :validate_optional_timeline_diff_report},
    {:field, "source_timeline_diff_summary", Orbital.Review.Contracts.TimelineArtifactValidation,
     :validate_optional_timeline_diff_summary},
    {:field, "source_timeline_integrity_report",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_integrity_report},
    {:field, "source_timeline_dependency_impact_summary",
     Orbital.Review.Contracts.TimelineArtifactValidation,
     :validate_optional_timeline_dependency_impact_summary},
    {:field, "source_timeline_lifecycle_state_summary",
     Orbital.Review.Contracts.TimelineArtifactValidation,
     :validate_optional_timeline_lifecycle_state_summary},
    {:field, "source_timeline_activity_precondition_summaries",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_activity_precondition_summaries},
    {:field, "source_timeline_activity_lifecycle_states",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_activity_lifecycle_states},
    {:field, "source_timeline_activity_states", Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_activity_states},
    {:field, "source_timeline_preservation_statuses",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_preservation_statuses},
    {:field, "source_timeline_publication_summaries",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_publication_summaries},
    {:field, "source_timeline_preservation_report",
     Orbital.Review.Contracts.TimelineSourceValidation,
     :validate_optional_timeline_preservation_report},
    {:field, "source_timeline_transition_application_report",
     Orbital.Timeline.TransitionApplicationChecks,
     :validate_optional_timeline_transition_application_report},
    {:field, "source_timeline_transition_application_summary",
     Orbital.Timeline.TransitionApplicationChecks,
     :validate_optional_timeline_transition_application_summary_source},
    {:field, "source_operational_timeline_report",
     Orbital.Timeline.Contracts.OperationalTimelineValidation, :validate_optional_report_at_path},
    {:field, "timeline_transition_application_report",
     Orbital.Timeline.TransitionApplicationChecks,
     :validate_optional_timeline_transition_application_report},
    {:artifact, CampaignRepairTimelineTransitionContracts},
    {:field, "source_command_window_report", Orbital.Review.Contracts.CommandWindowValidation,
     :validate_optional_report_at_path},
    {:field, "source_maneuver_review_report",
     Orbital.Campaign.Contracts.DecisionSupportValidation,
     :validate_optional_maneuver_review_artifact},
    {:artifact, CampaignRepairCommandWindowContracts},
    {:artifact, CampaignRepairSchedulerHandoffContracts},
    {:artifact, CampaignRepairCommandWindowHandoffContracts},
    {:artifact, CampaignRepairManeuverReviewHandoffContracts},
    {:artifact, CampaignRepairGeneratedConstraintHandoffContracts},
    {:artifact, CampaignRepairConstraintHandoffContracts},
    {:artifact, CampaignRepairObjectiveSatisfactionHandoffContracts},
    {:artifact, CampaignRepairProvenanceHandoffContracts},
    {:artifact, CampaignRepairApprovalHandoffContracts},
    {:artifact, CampaignRepairPlanDeltaHandoffContracts},
    {:artifact, CampaignRepairWarningHandoffContracts},
    {:artifact, CampaignRepairScoreTermHandoffContracts},
    {:artifact, CampaignRepairSourceSchemaValidationBatchHandoffContracts},
    {:artifact, CampaignRepairSourceSchemaValidationReportHandoffContracts},
    {:artifact, CampaignRepairSourceModelAcceptanceHandoffContracts},
    {:artifact, CampaignRepairSourceValidationSafetyCaseHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalExecutionBoundaryHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalImportEligibilityHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalQualityGateHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalQualityGateImportReadinessHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalQualityGateOperatorTrainingHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalQualityGateSchemaValidationHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalQualityGateUnavailableResourceHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalReadinessGateHandoffContracts},
    {:artifact, CampaignRepairSourceOperationalTimelineHandoffContracts},
    {:artifact, CampaignRepairSourceProviderCounterofferHandoffContracts},
    {:artifact, CampaignRepairSourceResourceProjectionFlowSummaryHandoffContracts},
    {:artifact, CampaignRepairSourceScoreTermHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineActivityLifecycleStateHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineActivityPreconditionHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineActivityStateHandoffContracts},
    {:artifact, CampaignRepairObjectiveTradeoffHandoffContracts},
    {:artifact, CampaignRepairSourceObjectiveTradeoffHandoffContracts},
    {:artifact, CampaignRepairCandidateDiffHandoffContracts},
    {:artifact, CampaignRepairCandidateRejectionHandoffContracts},
    {:artifact, CampaignRepairContactFilterHandoffContracts},
    {:artifact, CampaignRepairResourceFilterHandoffContracts},
    {:artifact, CampaignRepairResourceFilterSummaryHandoffContracts},
    {:artifact, CampaignRepairStationCalendarHandoffContracts},
    {:artifact, CampaignRepairStationCalendarPrecedenceSummaryHandoffContracts},
    {:artifact, CampaignRepairStationReservationHandoffContracts},
    {:artifact, CampaignRepairStationReservationHoldImportReadinessSummaryHandoffContracts},
    {:artifact, CampaignRepairStationReservationHoldSummaryHandoffContracts},
    {:artifact, CampaignRepairStationReservationReviewSummaryHandoffContracts},
    {:artifact, CampaignRepairResourceProjectionHandoffContracts},
    {:artifact, CampaignRepairRealizedFeedbackHandoffContracts},
    {:artifact, CampaignRepairRealizedStateSnapshotHandoffContracts},
    {:artifact, CampaignRepairFreshnessHandoffContracts},
    {:artifact, CampaignRepairRefreshBudgetHandoffContracts},
    {:artifact, CampaignRepairContactAllocationCapacityPackHandoffContracts},
    {:artifact, CampaignRepairContactAllocationHandoffContracts},
    {:artifact, CampaignRepairContactContentionReportHandoffContracts},
    {:artifact, CampaignRepairContactContentionResolutionReportHandoffContracts},
    {:artifact, CampaignRepairContactContentionResolutionSummaryHandoffContracts},
    {:artifact, CampaignRepairContactIntentHandoffContracts},
    {:artifact, CampaignRepairContactIntentSummaryHandoffContracts},
    {:artifact, CampaignRepairLinkCapacityHandoffContracts},
    {:artifact, CampaignRepairTimelineTransitionHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineDependencyImpactHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineDiffHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineDiffSummaryHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineIntegrityHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineLifecycleStateSummaryHandoffContracts},
    {:artifact, CampaignRepairSourceTimelinePreservationReportHandoffContracts},
    {:artifact, CampaignRepairSourceTimelinePreservationStatusHandoffContracts},
    {:artifact, CampaignRepairSourceTimelinePublicationSummaryHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineTransitionApplicationReportHandoffContracts},
    {:artifact, CampaignRepairSourceTimelineTransitionApplicationSummaryHandoffContracts},
    {:artifact, CampaignRepairOperationalTimelineHandoffContracts},
    {:artifact, CampaignRepairQualityGateHandoffContracts},
    {:artifact, CampaignRepairOperationalReadinessHandoffContracts},
    {:field, "source_operational_readiness_report", Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_readiness_report},
    {:field, "source_operational_import_eligibility_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_import_eligibility_summary},
    {:field, "source_operational_readiness_gate_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_readiness_gate_summary},
    {:field, "source_operational_execution_boundary_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_execution_boundary_summary},
    {:field, "source_operational_quality_gate_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_quality_gate_summary},
    {:field, "source_operational_quality_gate_unavailable_resource_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_quality_gate_unavailable_resource_summary},
    {:field, "source_operational_quality_gate_operator_training_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_quality_gate_operator_training_summary},
    {:field, "source_operational_quality_gate_schema_validation_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_quality_gate_schema_validation_summary},
    {:field, "source_operational_quality_gate_import_readiness_summary",
     Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_operational_quality_gate_import_readiness_summary},
    {:field, "source_quality_gate_report", Orbital.Campaign.OperationalReadiness.Checks,
     :validate_optional_quality_gate_report},
    {:field, "source_schema_validation_report",
     Orbital.Replanning.Contracts.SchemaOperationsValidation,
     :validate_optional_schema_validation_report},
    {:field, "source_schema_validation_batch_report",
     Orbital.Replanning.Contracts.SchemaOperationsValidation,
     :validate_optional_schema_validation_batch_report},
    {:field, "source_model_acceptance_report",
     Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation,
     :validate_optional_model_acceptance_report},
    {:field, "source_validation_safety_case_summary",
     Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation,
     :validate_optional_safety_case_summary},
    {:field, "source_provider_counteroffer_report",
     Orbital.Review.Contracts.ProviderCounterofferValidation, :validate_optional_report},
    {:field, "source_provider_counteroffer_review_summary",
     Orbital.Review.Contracts.ProviderCounterofferValidation, :validate_optional_review_summary},
    {:field, "source_provider_counteroffer_plan_impact_summary",
     Orbital.Review.Contracts.ProviderCounterofferValidation,
     :validate_optional_plan_impact_summary},
    {:field, "source_provider_counteroffer_import_readiness_summary",
     Orbital.Review.Contracts.ProviderCounterofferValidation,
     :validate_optional_import_readiness_summary},
    {:artifact, CampaignRepairReadinessSourceContracts},
    {:value, "objective_tradeoff_report",
     Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_objective_tradeoff_report},
    {:field, "source_objective_tradeoff_report",
     Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_objective_tradeoff_report_at},
    {:value, "constraint_report", Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_constraint_report},
    {:field, "source_constraint_report",
     Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_constraint_report_at},
    {:field, "source_objective_satisfaction_report",
     Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_objective_satisfaction_report_at},
    {:artifact, CampaignRepairConstraintContracts},
    {:value, "contact_allocation_report",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_report},
    {:artifact, CampaignRepairContactAllocationContracts},
    {:value, "score_term_report", Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_score_term_report},
    {:field, "source_score_term_report",
     Orbital.Campaign.Contracts.CampaignDecisionSupportValidation,
     :validate_optional_score_term_report_at},
    {:artifact, CampaignRepairScoreContracts},
    {:artifact, Orbital.Replanning.Contracts.CampaignRepairObjectiveTradeoffContracts},
    {:artifact, CampaignRepairCandidateDiffRankingContracts},
    {:artifact, CampaignRepairCandidateRejectionRankingContracts},
    {:artifact, CampaignRepairCandidateValueContracts},
    {:artifact, CampaignRepairReplacementEligibilityContracts},
    {:artifact, CampaignRepairReplacementCompletenessContracts},
    {:artifact, CampaignRepairContactContentionResolutionPressureContracts},
    {:artifact, CampaignRepairContactIntentPressureContracts},
    {:artifact, CampaignRepairLinkCapacityPressureContracts},
    {:artifact, CampaignRepairResourcePressureContracts},
    {:artifact, CampaignRepairScheduleRankingContracts},
    {:artifact, CampaignRepairStationPressureContracts},
    {:value, "link_capacity_report", Orbital.Contacts.ContactPlanning.LinkCapacity.Checks,
     :validate_optional_report},
    {:field, "source_link_capacity_report", Orbital.Contacts.ContactPlanning.LinkCapacity.Checks,
     :validate_optional_report_at},
    {:field, "source_link_capacity_summary", Orbital.Contacts.ContactPlanning.LinkCapacity.Checks,
     :validate_optional_summary_at},
    {:field, "source_relay_data_path_summary",
     Orbital.Contacts.ContactPlanning.LinkCapacity.Checks,
     :validate_optional_relay_data_path_summary_at},
    {:field, "source_candidate_diff_report", Orbital.Campaign.CandidateRefresh.DiffChecks,
     :validate_optional_report},
    {:field, "source_candidate_refresh_provenance",
     Orbital.Campaign.Contracts.CandidateRefreshReportContracts, :validate_optional_provenance},
    {:field, "source_candidate_refresh_model_limits",
     Orbital.Campaign.Contracts.CandidateRefreshModelLimitContracts, :validate},
    {:field, "source_candidate_refresh_accepted_planning_state",
     Orbital.Campaign.Contracts.CandidateRefreshAcceptedPlanningStateContracts, :validate},
    {:field, "source_candidate_refresh_remaining_horizon",
     Orbital.Campaign.CandidateRefresh.WindowChecks,
     :validate_optional_embedded_remaining_horizon},
    {:field, "source_candidate_refresh_operational_feedback",
     Orbital.Campaign.Contracts.OperationalFeedbackContracts, :validate_at},
    {:field, "source_validation_records",
     Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation,
     :validate_optional_validation_records},
    {:field, "source_refreshed_windows", Orbital.Campaign.CandidateRefresh.WindowChecks,
     :validate_optional_refreshed_windows},
    {:field, "source_window_lineage", Orbital.Resources.SourceWindowLineage.Checks,
     :validate_optional_source_window_lineage},
    {:field, "source_candidate_rejection_report",
     Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks,
     :validate_optional_report},
    {:field, "source_freshness_report",
     Orbital.Campaign.CandidateRefresh.FreshnessReportSpec.Checks, :validate_optional},
    {:field, "source_refresh_budget_report",
     Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec.Checks, :validate_optional},
    {:field, "source_contact_allocation_report",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_report_at},
    {:field, "source_contact_allocation_summary",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_summary},
    {:field, "source_contact_allocation_summaries",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks, :validate_optional_summaries},
    {:field, "source_contact_allocation_station_pressure_summary",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_station_pressure_summary},
    {:field, "source_contact_allocation_station_pressure_summaries",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_station_pressure_summaries},
    {:field, "source_contact_allocation_reservation_conflict_summary",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_reservation_conflict_summary},
    {:field, "source_contact_allocation_reservation_conflict_summaries",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_reservation_conflict_summaries},
    {:field, "source_contact_allocation_capacity_pack_summary",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_capacity_pack_summary},
    {:field, "source_contact_allocation_capacity_pack_summaries",
     Orbital.Contacts.ContactPlanning.ContactAllocation.Checks,
     :validate_optional_capacity_pack_summaries},
    {:field, "source_contact_contention_report",
     Orbital.Contacts.ContactPlanning.ContactContention.Checks,
     :validate_optional_contention_report},
    {:field, "source_contact_contention_resolution_report",
     Orbital.Contacts.ContactPlanning.ContactContention.Checks,
     :validate_optional_contention_resolution_report},
    {:field, "source_contact_contention_resolution_summary",
     Orbital.Contacts.ContactPlanning.ContactContention.Checks,
     :validate_optional_contention_resolution_summary},
    {:field, "source_station_reservation_report",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_report},
    {:field, "source_station_reservation_review_summary",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_review_summary},
    {:field, "source_station_reservation_hold_import_readiness_summary",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks,
     :validate_optional_hold_import_readiness_summary},
    {:field, "source_station_reservation_hold_summary",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_hold_summary},
    {:field, "source_station_calendar_precedence_summary",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks,
     :validate_optional_calendar_precedence_summary},
    {:field, "source_station_calendar_provider",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_calendar_provider},
    {:field, "source_station_calendar_report",
     Orbital.Contacts.GroundNetwork.StationCalendar.Checks, :validate_optional_calendar_report},
    {:artifact, CampaignRepairApprovalRequirementActivityContracts},
    {:artifact, CampaignRepairApprovalDecisionContracts}
  ]

  def validate(issues, artifact) do
    issues
    |> Orbital.Campaign.Planner.RealizedStateSnapshotSpec.Checks.validate(
      "$.realized_state_snapshot",
      Map.get(artifact, "realized_state_snapshot", %{})
    )
    |> Orbital.Artifact.CollectionValidation.validate_rows(
      "$.activities",
      Map.get(artifact, "activities", []),
      &Orbital.Activity.Contracts.ActivityContracts.validate/3
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.source_suppressed_candidate_activities",
      Map.get(artifact, "source_suppressed_candidate_activities"),
      &Orbital.Campaign.CandidateRefresh.CandidateActivitySpec.Checks.validate/3
    )
    |> CampaignRepairReplacementRankingContracts.validate_activities(
      "$.activities",
      Map.get(artifact, "activities", []),
      Map.get(artifact, "deltas", [])
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.preserved_activities",
      Map.get(artifact, "preserved_activities"),
      &Orbital.Activity.Contracts.ActivityContracts.validate/3
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.approval_rule_matches",
      Map.get(artifact, "approval_rule_matches"),
      &Orbital.Governance.Contracts.PolicyValidation.validate_rule_match/3
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.source_contact_intents",
      Map.get(artifact, "source_contact_intents"),
      &Orbital.Campaign.Contracts.ContactIntentContracts.validate/3
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.source_resource_summaries",
      Map.get(artifact, "source_resource_summaries"),
      &Orbital.Resources.ResourceSummary.ReportSpec.Checks.validate/3
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_assumptions",
      :map
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_model_limits",
      :list
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_accepted_planning_state",
      :map
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_remaining_horizon",
      :map
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_warnings",
      :list
    )
    |> Orbital.Artifact.PrimitiveValidation.validate_string_list_items(
      "$",
      artifact,
      "source_candidate_refresh_warnings"
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_provider_reservation_request_summary(
      "$.source_contact_allocation_provider_reservation_request_summary",
      Map.get(
        artifact,
        "source_contact_allocation_provider_reservation_request_summary"
      )
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_provider_reservation_request_summaries(
      "$.source_contact_allocation_provider_reservation_request_summaries",
      Map.get(
        artifact,
        "source_contact_allocation_provider_reservation_request_summaries"
      )
    )
    |> Orbital.Artifact.CollectionValidation.validate_rows(
      "$.deltas",
      Map.get(artifact, "deltas", []),
      &Orbital.Replanning.PlanDeltaSpec.Checks.validate/3
    )
    |> Orbital.Artifact.CollectionValidation.validate_rows(
      "$.approval_requirements",
      Map.get(artifact, "approval_requirements", []),
      &Orbital.Governance.Contracts.PolicyValidation.validate_approval_requirement/3
    )
    |> Orbital.Governance.Contracts.PolicyValidation.validate_decision(
      "$.policy_decision",
      Map.get(artifact, "policy_decision", %{})
    )
    |> Orbital.Artifact.PrimitiveValidation.require_nested(
      "$.repair_metadata",
      Map.get(artifact, "repair_metadata", %{}),
      ["repair_id", "source_plan_id", "delta_count", "approval_required_count"]
    )
    |> Orbital.Artifact.StableIdValidation.validate_stable_ids(
      "$.repair_metadata",
      Map.get(artifact, "repair_metadata", %{}),
      ["repair_id", "source_plan_id"]
    )
    |> validate_timeline_protection_metadata(artifact)
    |> run_declared_checks(artifact)
  end

  defp run_declared_checks(issues, artifact),
    do: Enum.reduce(@declared_checks, issues, &run_declared_check(&1, &2, artifact))

  defp run_declared_check({:artifact, module}, issues, artifact),
    do: module.validate(issues, artifact)

  defp run_declared_check({:field, field, module, fun}, issues, artifact),
    do: apply(module, fun, [issues, "$." <> field, Map.get(artifact, field)])

  defp run_declared_check({:value, field, module, fun}, issues, artifact),
    do: apply(module, fun, [issues, Map.get(artifact, field)])

  def validate_timeline_protection_metadata(issues, artifact) do
    repair_metadata = Map.get(artifact, "repair_metadata")

    timeline_protection =
      if is_map(repair_metadata), do: Map.get(repair_metadata, "timeline_protection")

    if is_map(repair_metadata) and is_map(timeline_protection) do
      expected =
        timeline_protection_summary(
          Map.get(artifact, "activities", []),
          Map.get(artifact, "deltas", [])
        )

      issues
      |> Orbital.Timeline.Contracts.TimelineContextValidation.validate_optional_timeline_protection_summary(
        "$.repair_metadata",
        repair_metadata,
        "timeline_protection"
      )
      |> validate_timeline_protection_fields(timeline_protection, expected)
    else
      issues
    end
  end

  defp validate_timeline_protection_fields(issues, protection, expected) do
    Enum.reduce(@timeline_protection_fields, issues, fn field, acc ->
      Orbital.Artifact.PrimitiveValidation.expect_field_equals(
        acc,
        "$.repair_metadata.timeline_protection",
        protection,
        field,
        Map.get(expected, field),
        "must equal row-derived repair timeline protection #{field}"
      )
    end)
  end

  defp timeline_protection_summary(activities, deltas) do
    activities = list_or_empty(activities)
    deltas = list_or_empty(deltas)

    preserved_locked_ids =
      activities
      |> Enum.filter(&(get_in(&1, ["repair", "reason"]) == "activity_locked_or_approved"))
      |> Enum.map(&Map.get(&1, "id"))
      |> stable_sorted_values()

    preserved_executed_ids =
      activities
      |> Enum.filter(&(get_in(&1, ["repair", "action"]) == "preserved_executed"))
      |> Enum.map(&Map.get(&1, "id"))
      |> stable_sorted_values()

    changed_locked_ids =
      deltas
      |> Enum.reject(&(&1["repair_action"] in ["preserved", "preserved_executed"]))
      |> Enum.filter(&timeline_protection_locked_or_approved?(&1["planned"] || %{}))
      |> Enum.map(&Map.get(&1, "activity_id"))
      |> stable_sorted_values()

    changed_executed_ids =
      deltas
      |> Enum.reject(&(&1["repair_action"] in ["preserved", "preserved_executed"]))
      |> Enum.filter(&(&1["status"] in ["completed", "executed", "partial"]))
      |> Enum.map(&Map.get(&1, "activity_id"))
      |> stable_sorted_values()

    %{
      "preserved_locked_or_approved_count" => length(preserved_locked_ids),
      "preserved_executed_count" => length(preserved_executed_ids),
      "changed_locked_or_approved_count" => length(changed_locked_ids),
      "changed_executed_count" => length(changed_executed_ids),
      "preserved_locked_or_approved_activity_ids" => preserved_locked_ids,
      "preserved_executed_activity_ids" => preserved_executed_ids,
      "changed_locked_or_approved_activity_ids" => changed_locked_ids,
      "changed_executed_activity_ids" => changed_executed_ids
    }
  end

  defp timeline_protection_locked_or_approved?(activity) when is_map(activity) do
    metadata = Map.get(activity, "metadata", %{})

    truthy?(Map.get(activity, "locked")) or
      truthy?(Map.get(activity, "approved")) or
      truthy?(Map.get(metadata, "locked")) or
      truthy?(Map.get(metadata, "approved")) or
      Map.get(activity, "approval_status") in ["approved", "locked"] or
      Map.get(metadata, "approval_status") in ["approved", "locked"]
  end

  defp timeline_protection_locked_or_approved?(_activity), do: false

  defp truthy?(value) when is_boolean(value), do: value

  defp truthy?(value) when is_number(value), do: value == 1

  defp truthy?(value) when is_binary(value) do
    String.downcase(String.trim(value)) in ["true", "1"]
  end

  defp truthy?(_value), do: false

  defp stable_sorted_values(values) do
    values
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp list_or_empty(values) when is_list(values), do: values
  defp list_or_empty(_values), do: []
end
