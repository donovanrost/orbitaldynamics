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

  def validate(issues, artifact) do
    issues
    |> Orbital.Campaign.Planner.RealizedStateSnapshotSpec.Checks.validate(
      "$.realized_state_snapshot",
      Map.get(artifact, "realized_state_snapshot", %{})
    )
    |> Orbital.Campaign.Contracts.RealizedStateValidation.validate_optional_snapshot(
      "$.source_realized_state_snapshot",
      Map.get(artifact, "source_realized_state_snapshot")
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
    |> CampaignRepairCandidatePoolContracts.validate(artifact)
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
    |> CampaignRepairProducedSurfaceContracts.validate(artifact)
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.source_contact_intents",
      Map.get(artifact, "source_contact_intents"),
      &Orbital.Campaign.Contracts.ContactIntentContracts.validate/3
    )
    |> Orbital.Campaign.Contracts.ContactIntentValidation.validate_optional_summary(
      "$.source_contact_intent_summary",
      Map.get(artifact, "source_contact_intent_summary")
    )
    |> Orbital.Artifact.CollectionValidation.validate_optional_rows(
      "$.source_resource_summaries",
      Map.get(artifact, "source_resource_summaries"),
      &Orbital.Resources.ResourceSummary.ReportSpec.Checks.validate/3
    )
    |> Orbital.Replanning.TimelineFeedback.ReportSpec.Checks.validate_optional(
      "$.source_timeline_feedback_report",
      Map.get(artifact, "source_timeline_feedback_report")
    )
    |> Orbital.Review.Contracts.TimelineArtifactValidation.validate_optional_timeline_diff_report(
      "$.source_timeline_diff_report",
      Map.get(artifact, "source_timeline_diff_report")
    )
    |> Orbital.Review.Contracts.TimelineArtifactValidation.validate_optional_timeline_diff_summary(
      "$.source_timeline_diff_summary",
      Map.get(artifact, "source_timeline_diff_summary")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_integrity_report(
      "$.source_timeline_integrity_report",
      Map.get(artifact, "source_timeline_integrity_report")
    )
    |> Orbital.Review.Contracts.TimelineArtifactValidation.validate_optional_timeline_dependency_impact_summary(
      "$.source_timeline_dependency_impact_summary",
      Map.get(artifact, "source_timeline_dependency_impact_summary")
    )
    |> Orbital.Review.Contracts.TimelineArtifactValidation.validate_optional_timeline_lifecycle_state_summary(
      "$.source_timeline_lifecycle_state_summary",
      Map.get(artifact, "source_timeline_lifecycle_state_summary")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_activity_precondition_summaries(
      "$.source_timeline_activity_precondition_summaries",
      Map.get(artifact, "source_timeline_activity_precondition_summaries")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_activity_lifecycle_states(
      "$.source_timeline_activity_lifecycle_states",
      Map.get(artifact, "source_timeline_activity_lifecycle_states")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_activity_states(
      "$.source_timeline_activity_states",
      Map.get(artifact, "source_timeline_activity_states")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_preservation_statuses(
      "$.source_timeline_preservation_statuses",
      Map.get(artifact, "source_timeline_preservation_statuses")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_publication_summaries(
      "$.source_timeline_publication_summaries",
      Map.get(artifact, "source_timeline_publication_summaries")
    )
    |> Orbital.Review.Contracts.TimelineSourceValidation.validate_optional_timeline_preservation_report(
      "$.source_timeline_preservation_report",
      Map.get(artifact, "source_timeline_preservation_report")
    )
    |> Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_report(
      "$.source_timeline_transition_application_report",
      Map.get(artifact, "source_timeline_transition_application_report")
    )
    |> Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_summary_source(
      "$.source_timeline_transition_application_summary",
      Map.get(artifact, "source_timeline_transition_application_summary")
    )
    |> Orbital.Timeline.Contracts.OperationalTimelineValidation.validate_optional_report_at_path(
      "$.source_operational_timeline_report",
      Map.get(artifact, "source_operational_timeline_report")
    )
    |> Orbital.Timeline.TransitionApplicationChecks.validate_optional_timeline_transition_application_report(
      "$.timeline_transition_application_report",
      Map.get(artifact, "timeline_transition_application_report")
    )
    |> CampaignRepairTimelineTransitionContracts.validate(artifact)
    |> Orbital.Review.Contracts.CommandWindowValidation.validate_optional_report_at_path(
      "$.source_command_window_report",
      Map.get(artifact, "source_command_window_report")
    )
    |> Orbital.Campaign.Contracts.DecisionSupportValidation.validate_optional_maneuver_review_artifact(
      "$.source_maneuver_review_report",
      Map.get(artifact, "source_maneuver_review_report")
    )
    |> CampaignRepairCommandWindowContracts.validate(artifact)
    |> CampaignRepairSchedulerHandoffContracts.validate(artifact)
    |> CampaignRepairCommandWindowHandoffContracts.validate(artifact)
    |> CampaignRepairManeuverReviewHandoffContracts.validate(artifact)
    |> CampaignRepairGeneratedConstraintHandoffContracts.validate(artifact)
    |> CampaignRepairConstraintHandoffContracts.validate(artifact)
    |> CampaignRepairObjectiveSatisfactionHandoffContracts.validate(artifact)
    |> CampaignRepairProvenanceHandoffContracts.validate(artifact)
    |> CampaignRepairApprovalHandoffContracts.validate(artifact)
    |> CampaignRepairPlanDeltaHandoffContracts.validate(artifact)
    |> CampaignRepairWarningHandoffContracts.validate(artifact)
    |> CampaignRepairScoreTermHandoffContracts.validate(artifact)
    |> CampaignRepairSourceSchemaValidationBatchHandoffContracts.validate(artifact)
    |> CampaignRepairSourceSchemaValidationReportHandoffContracts.validate(artifact)
    |> CampaignRepairSourceModelAcceptanceHandoffContracts.validate(artifact)
    |> CampaignRepairSourceValidationSafetyCaseHandoffContracts.validate(artifact)
    |> CampaignRepairSourceOperationalExecutionBoundaryHandoffContracts.validate(artifact)
    |> CampaignRepairSourceOperationalImportEligibilityHandoffContracts.validate(artifact)
    |> CampaignRepairSourceOperationalQualityGateHandoffContracts.validate(artifact)
    |> CampaignRepairSourceOperationalQualityGateImportReadinessHandoffContracts.validate(
      artifact
    )
    |> CampaignRepairSourceOperationalQualityGateOperatorTrainingHandoffContracts.validate(
      artifact
    )
    |> CampaignRepairSourceOperationalQualityGateSchemaValidationHandoffContracts.validate(
      artifact
    )
    |> CampaignRepairSourceOperationalQualityGateUnavailableResourceHandoffContracts.validate(
      artifact
    )
    |> CampaignRepairSourceOperationalReadinessGateHandoffContracts.validate(artifact)
    |> CampaignRepairSourceOperationalTimelineHandoffContracts.validate(artifact)
    |> CampaignRepairSourceProviderCounterofferHandoffContracts.validate(artifact)
    |> CampaignRepairSourceResourceProjectionFlowSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairSourceScoreTermHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineActivityLifecycleStateHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineActivityPreconditionHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineActivityStateHandoffContracts.validate(artifact)
    |> CampaignRepairObjectiveTradeoffHandoffContracts.validate(artifact)
    |> CampaignRepairSourceObjectiveTradeoffHandoffContracts.validate(artifact)
    |> CampaignRepairCandidateDiffHandoffContracts.validate(artifact)
    |> CampaignRepairCandidateRejectionHandoffContracts.validate(artifact)
    |> CampaignRepairContactFilterHandoffContracts.validate(artifact)
    |> CampaignRepairResourceFilterHandoffContracts.validate(artifact)
    |> CampaignRepairResourceFilterSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairStationCalendarHandoffContracts.validate(artifact)
    |> CampaignRepairStationCalendarPrecedenceSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairStationReservationHandoffContracts.validate(artifact)
    |> CampaignRepairStationReservationHoldImportReadinessSummaryHandoffContracts.validate(
      artifact
    )
    |> CampaignRepairStationReservationHoldSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairStationReservationReviewSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairResourceProjectionHandoffContracts.validate(artifact)
    |> CampaignRepairRealizedFeedbackHandoffContracts.validate(artifact)
    |> CampaignRepairRealizedStateSnapshotHandoffContracts.validate(artifact)
    |> CampaignRepairFreshnessHandoffContracts.validate(artifact)
    |> CampaignRepairRefreshBudgetHandoffContracts.validate(artifact)
    |> CampaignRepairContactAllocationCapacityPackHandoffContracts.validate(artifact)
    |> CampaignRepairContactAllocationHandoffContracts.validate(artifact)
    |> CampaignRepairContactContentionReportHandoffContracts.validate(artifact)
    |> CampaignRepairContactContentionResolutionReportHandoffContracts.validate(artifact)
    |> CampaignRepairContactContentionResolutionSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairContactIntentHandoffContracts.validate(artifact)
    |> CampaignRepairContactIntentSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairLinkCapacityHandoffContracts.validate(artifact)
    |> CampaignRepairTimelineTransitionHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineDependencyImpactHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineDiffHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineDiffSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineIntegrityHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineLifecycleStateSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelinePreservationReportHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelinePreservationStatusHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelinePublicationSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineTransitionApplicationReportHandoffContracts.validate(artifact)
    |> CampaignRepairSourceTimelineTransitionApplicationSummaryHandoffContracts.validate(artifact)
    |> CampaignRepairOperationalTimelineHandoffContracts.validate(artifact)
    |> CampaignRepairQualityGateHandoffContracts.validate(artifact)
    |> CampaignRepairOperationalReadinessHandoffContracts.validate(artifact)
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_readiness_report(
      "$.source_operational_readiness_report",
      Map.get(artifact, "source_operational_readiness_report")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_import_eligibility_summary(
      "$.source_operational_import_eligibility_summary",
      Map.get(artifact, "source_operational_import_eligibility_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_readiness_gate_summary(
      "$.source_operational_readiness_gate_summary",
      Map.get(artifact, "source_operational_readiness_gate_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_execution_boundary_summary(
      "$.source_operational_execution_boundary_summary",
      Map.get(artifact, "source_operational_execution_boundary_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_quality_gate_summary(
      "$.source_operational_quality_gate_summary",
      Map.get(artifact, "source_operational_quality_gate_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_quality_gate_unavailable_resource_summary(
      "$.source_operational_quality_gate_unavailable_resource_summary",
      Map.get(artifact, "source_operational_quality_gate_unavailable_resource_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_quality_gate_operator_training_summary(
      "$.source_operational_quality_gate_operator_training_summary",
      Map.get(artifact, "source_operational_quality_gate_operator_training_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_quality_gate_schema_validation_summary(
      "$.source_operational_quality_gate_schema_validation_summary",
      Map.get(artifact, "source_operational_quality_gate_schema_validation_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_operational_quality_gate_import_readiness_summary(
      "$.source_operational_quality_gate_import_readiness_summary",
      Map.get(artifact, "source_operational_quality_gate_import_readiness_summary")
    )
    |> Orbital.Campaign.OperationalReadiness.Checks.validate_optional_quality_gate_report(
      "$.source_quality_gate_report",
      Map.get(artifact, "source_quality_gate_report")
    )
    |> Orbital.Replanning.Contracts.SchemaOperationsValidation.validate_optional_schema_validation_report(
      "$.source_schema_validation_report",
      Map.get(artifact, "source_schema_validation_report")
    )
    |> Orbital.Replanning.Contracts.SchemaOperationsValidation.validate_optional_schema_validation_batch_report(
      "$.source_schema_validation_batch_report",
      Map.get(artifact, "source_schema_validation_batch_report")
    )
    |> Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation.validate_optional_model_acceptance_report(
      "$.source_model_acceptance_report",
      Map.get(artifact, "source_model_acceptance_report")
    )
    |> Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation.validate_optional_safety_case_summary(
      "$.source_validation_safety_case_summary",
      Map.get(artifact, "source_validation_safety_case_summary")
    )
    |> Orbital.Review.Contracts.ProviderCounterofferValidation.validate_optional_report(
      "$.source_provider_counteroffer_report",
      Map.get(artifact, "source_provider_counteroffer_report")
    )
    |> Orbital.Review.Contracts.ProviderCounterofferValidation.validate_optional_review_summary(
      "$.source_provider_counteroffer_review_summary",
      Map.get(artifact, "source_provider_counteroffer_review_summary")
    )
    |> Orbital.Review.Contracts.ProviderCounterofferValidation.validate_optional_plan_impact_summary(
      "$.source_provider_counteroffer_plan_impact_summary",
      Map.get(artifact, "source_provider_counteroffer_plan_impact_summary")
    )
    |> Orbital.Review.Contracts.ProviderCounterofferValidation.validate_optional_import_readiness_summary(
      "$.source_provider_counteroffer_import_readiness_summary",
      Map.get(artifact, "source_provider_counteroffer_import_readiness_summary")
    )
    |> CampaignRepairReadinessSourceContracts.validate(artifact)
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report(
      Map.get(artifact, "objective_tradeoff_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report_at(
      "$.source_objective_tradeoff_report",
      Map.get(artifact, "source_objective_tradeoff_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_constraint_report(
      Map.get(artifact, "constraint_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_constraint_report_at(
      "$.source_constraint_report",
      Map.get(artifact, "source_constraint_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_objective_satisfaction_report_at(
      "$.source_objective_satisfaction_report",
      Map.get(artifact, "source_objective_satisfaction_report")
    )
    |> CampaignRepairConstraintContracts.validate(artifact)
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report(
      Map.get(artifact, "contact_allocation_report")
    )
    |> CampaignRepairContactAllocationContracts.validate(artifact)
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_score_term_report(
      Map.get(artifact, "score_term_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_score_term_report_at(
      "$.source_score_term_report",
      Map.get(artifact, "source_score_term_report")
    )
    |> CampaignRepairScoreContracts.validate(artifact)
    |> Orbital.Replanning.Contracts.CampaignRepairObjectiveTradeoffContracts.validate(artifact)
    |> CampaignRepairCandidateDiffRankingContracts.validate(artifact)
    |> CampaignRepairCandidateRejectionRankingContracts.validate(artifact)
    |> CampaignRepairCandidateValueContracts.validate(artifact)
    |> CampaignRepairReplacementEligibilityContracts.validate(artifact)
    |> CampaignRepairReplacementCompletenessContracts.validate(artifact)
    |> CampaignRepairContactContentionResolutionPressureContracts.validate(artifact)
    |> CampaignRepairContactIntentPressureContracts.validate(artifact)
    |> CampaignRepairLinkCapacityPressureContracts.validate(artifact)
    |> CampaignRepairResourcePressureContracts.validate(artifact)
    |> CampaignRepairScheduleRankingContracts.validate(artifact)
    |> CampaignRepairStationPressureContracts.validate(artifact)
    |> Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report(
      Map.get(artifact, "link_capacity_report")
    )
    |> Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report_at(
      "$.source_link_capacity_report",
      Map.get(artifact, "source_link_capacity_report")
    )
    |> Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_summary_at(
      "$.source_link_capacity_summary",
      Map.get(artifact, "source_link_capacity_summary")
    )
    |> Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_relay_data_path_summary_at(
      "$.source_relay_data_path_summary",
      Map.get(artifact, "source_relay_data_path_summary")
    )
    |> Orbital.Campaign.CandidateRefresh.DiffChecks.validate_optional_report(
      "$.source_candidate_diff_report",
      Map.get(artifact, "source_candidate_diff_report")
    )
    |> Orbital.Campaign.Contracts.CandidateRefreshReportContracts.validate_optional_provenance(
      "$.source_candidate_refresh_provenance",
      Map.get(artifact, "source_candidate_refresh_provenance")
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
    |> Orbital.Campaign.Contracts.CandidateRefreshModelLimitContracts.validate(
      "$.source_candidate_refresh_model_limits",
      Map.get(artifact, "source_candidate_refresh_model_limits")
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_accepted_planning_state",
      :map
    )
    |> Orbital.Campaign.Contracts.CandidateRefreshAcceptedPlanningStateContracts.validate(
      "$.source_candidate_refresh_accepted_planning_state",
      Map.get(artifact, "source_candidate_refresh_accepted_planning_state")
    )
    |> Orbital.Artifact.PrimitiveValidation.expect_optional_type(
      "$",
      artifact,
      "source_candidate_refresh_remaining_horizon",
      :map
    )
    |> Orbital.Campaign.CandidateRefresh.WindowChecks.validate_optional_embedded_remaining_horizon(
      "$.source_candidate_refresh_remaining_horizon",
      Map.get(artifact, "source_candidate_refresh_remaining_horizon")
    )
    |> Orbital.Campaign.Contracts.OperationalFeedbackContracts.validate_at(
      "$.source_candidate_refresh_operational_feedback",
      Map.get(artifact, "source_candidate_refresh_operational_feedback")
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
    |> Orbital.CampaignEvidence.Contracts.ValidationArtifactValidation.validate_optional_validation_records(
      "$.source_validation_records",
      Map.get(artifact, "source_validation_records")
    )
    |> Orbital.Campaign.CandidateRefresh.WindowChecks.validate_optional_refreshed_windows(
      "$.source_refreshed_windows",
      Map.get(artifact, "source_refreshed_windows")
    )
    |> Orbital.Resources.SourceWindowLineage.Checks.validate_optional_source_window_lineage(
      "$.source_window_lineage",
      Map.get(artifact, "source_window_lineage")
    )
    |> Orbital.Campaign.CandidateRefresh.CandidateRejectionReportSpec.Checks.validate_optional_report(
      "$.source_candidate_rejection_report",
      Map.get(artifact, "source_candidate_rejection_report")
    )
    |> Orbital.Campaign.CandidateRefresh.FreshnessReportSpec.Checks.validate_optional(
      "$.source_freshness_report",
      Map.get(artifact, "source_freshness_report")
    )
    |> Orbital.Campaign.CandidateRefresh.RefreshBudgetReportSpec.Checks.validate_optional(
      "$.source_refresh_budget_report",
      Map.get(artifact, "source_refresh_budget_report")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report_at(
      "$.source_contact_allocation_report",
      Map.get(artifact, "source_contact_allocation_report")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_summary(
      "$.source_contact_allocation_summary",
      Map.get(artifact, "source_contact_allocation_summary")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_summaries(
      "$.source_contact_allocation_summaries",
      Map.get(artifact, "source_contact_allocation_summaries")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_station_pressure_summary(
      "$.source_contact_allocation_station_pressure_summary",
      Map.get(artifact, "source_contact_allocation_station_pressure_summary")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_station_pressure_summaries(
      "$.source_contact_allocation_station_pressure_summaries",
      Map.get(artifact, "source_contact_allocation_station_pressure_summaries")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_reservation_conflict_summary(
      "$.source_contact_allocation_reservation_conflict_summary",
      Map.get(artifact, "source_contact_allocation_reservation_conflict_summary")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_reservation_conflict_summaries(
      "$.source_contact_allocation_reservation_conflict_summaries",
      Map.get(artifact, "source_contact_allocation_reservation_conflict_summaries")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_capacity_pack_summary(
      "$.source_contact_allocation_capacity_pack_summary",
      Map.get(artifact, "source_contact_allocation_capacity_pack_summary")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_capacity_pack_summaries(
      "$.source_contact_allocation_capacity_pack_summaries",
      Map.get(artifact, "source_contact_allocation_capacity_pack_summaries")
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
    |> Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_report(
      "$.source_contact_contention_report",
      Map.get(artifact, "source_contact_contention_report")
    )
    |> Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_report(
      "$.source_contact_contention_resolution_report",
      Map.get(artifact, "source_contact_contention_resolution_report")
    )
    |> Orbital.Contacts.ContactPlanning.ContactContention.Checks.validate_optional_contention_resolution_summary(
      "$.source_contact_contention_resolution_summary",
      Map.get(artifact, "source_contact_contention_resolution_summary")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_report(
      "$.source_station_reservation_report",
      Map.get(artifact, "source_station_reservation_report")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_review_summary(
      "$.source_station_reservation_review_summary",
      Map.get(artifact, "source_station_reservation_review_summary")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_hold_import_readiness_summary(
      "$.source_station_reservation_hold_import_readiness_summary",
      Map.get(artifact, "source_station_reservation_hold_import_readiness_summary")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_hold_summary(
      "$.source_station_reservation_hold_summary",
      Map.get(artifact, "source_station_reservation_hold_summary")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_precedence_summary(
      "$.source_station_calendar_precedence_summary",
      Map.get(artifact, "source_station_calendar_precedence_summary")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_provider(
      "$.source_station_calendar_provider",
      Map.get(artifact, "source_station_calendar_provider")
    )
    |> Orbital.Contacts.GroundNetwork.StationCalendar.Checks.validate_optional_calendar_report(
      "$.source_station_calendar_report",
      Map.get(artifact, "source_station_calendar_report")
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
    |> CampaignRepairApprovalRequirementActivityContracts.validate(artifact)
    |> Orbital.Governance.Contracts.PolicyValidation.validate_decision(
      "$.policy_decision",
      Map.get(artifact, "policy_decision", %{})
    )
    |> CampaignRepairApprovalDecisionContracts.validate(artifact)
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
  end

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
