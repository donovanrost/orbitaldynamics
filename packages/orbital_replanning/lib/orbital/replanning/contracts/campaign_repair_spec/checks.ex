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

  # Whole-artifact handoff validators: `Module.validate(issues, artifact)`, in order. The
  # `source_*` field checks are declared on the spec fields (`check:`).
  @artifact_checks [
    CampaignRepairCandidatePoolContracts,
    CampaignRepairProducedSurfaceContracts,
    CampaignRepairTimelineTransitionContracts,
    CampaignRepairCommandWindowContracts,
    CampaignRepairSchedulerHandoffContracts,
    CampaignRepairCommandWindowHandoffContracts,
    CampaignRepairManeuverReviewHandoffContracts,
    CampaignRepairGeneratedConstraintHandoffContracts,
    CampaignRepairConstraintHandoffContracts,
    CampaignRepairObjectiveSatisfactionHandoffContracts,
    CampaignRepairProvenanceHandoffContracts,
    CampaignRepairApprovalHandoffContracts,
    CampaignRepairPlanDeltaHandoffContracts,
    CampaignRepairWarningHandoffContracts,
    CampaignRepairScoreTermHandoffContracts,
    CampaignRepairSourceSchemaValidationBatchHandoffContracts,
    CampaignRepairSourceSchemaValidationReportHandoffContracts,
    CampaignRepairSourceModelAcceptanceHandoffContracts,
    CampaignRepairSourceValidationSafetyCaseHandoffContracts,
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
    CampaignRepairSourceScoreTermHandoffContracts,
    CampaignRepairSourceTimelineActivityLifecycleStateHandoffContracts,
    CampaignRepairSourceTimelineActivityPreconditionHandoffContracts,
    CampaignRepairSourceTimelineActivityStateHandoffContracts,
    CampaignRepairObjectiveTradeoffHandoffContracts,
    CampaignRepairSourceObjectiveTradeoffHandoffContracts,
    CampaignRepairCandidateDiffHandoffContracts,
    CampaignRepairCandidateRejectionHandoffContracts,
    CampaignRepairContactFilterHandoffContracts,
    CampaignRepairResourceFilterHandoffContracts,
    CampaignRepairResourceFilterSummaryHandoffContracts,
    CampaignRepairStationCalendarHandoffContracts,
    CampaignRepairStationCalendarPrecedenceSummaryHandoffContracts,
    CampaignRepairStationReservationHandoffContracts,
    CampaignRepairStationReservationHoldImportReadinessSummaryHandoffContracts,
    CampaignRepairStationReservationHoldSummaryHandoffContracts,
    CampaignRepairStationReservationReviewSummaryHandoffContracts,
    CampaignRepairResourceProjectionHandoffContracts,
    CampaignRepairRealizedFeedbackHandoffContracts,
    CampaignRepairRealizedStateSnapshotHandoffContracts,
    CampaignRepairFreshnessHandoffContracts,
    CampaignRepairRefreshBudgetHandoffContracts,
    CampaignRepairContactAllocationCapacityPackHandoffContracts,
    CampaignRepairContactAllocationHandoffContracts,
    CampaignRepairContactContentionReportHandoffContracts,
    CampaignRepairContactContentionResolutionReportHandoffContracts,
    CampaignRepairContactContentionResolutionSummaryHandoffContracts,
    CampaignRepairContactIntentHandoffContracts,
    CampaignRepairContactIntentSummaryHandoffContracts,
    CampaignRepairLinkCapacityHandoffContracts,
    CampaignRepairTimelineTransitionHandoffContracts,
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
    CampaignRepairOperationalTimelineHandoffContracts,
    CampaignRepairQualityGateHandoffContracts,
    CampaignRepairOperationalReadinessHandoffContracts,
    CampaignRepairReadinessSourceContracts,
    CampaignRepairConstraintContracts,
    CampaignRepairContactAllocationContracts,
    CampaignRepairScoreContracts,
    Orbital.Replanning.Contracts.CampaignRepairObjectiveTradeoffContracts,
    CampaignRepairCandidateDiffRankingContracts,
    CampaignRepairCandidateRejectionRankingContracts,
    CampaignRepairCandidateValueContracts,
    CampaignRepairReplacementEligibilityContracts,
    CampaignRepairReplacementCompletenessContracts,
    CampaignRepairContactContentionResolutionPressureContracts,
    CampaignRepairContactIntentPressureContracts,
    CampaignRepairLinkCapacityPressureContracts,
    CampaignRepairResourcePressureContracts,
    CampaignRepairScheduleRankingContracts,
    CampaignRepairStationPressureContracts,
    CampaignRepairApprovalRequirementActivityContracts,
    CampaignRepairApprovalDecisionContracts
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
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_objective_tradeoff_report(
      Map.get(artifact, "objective_tradeoff_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_constraint_report(
      Map.get(artifact, "constraint_report")
    )
    |> Orbital.Contacts.ContactPlanning.ContactAllocation.Checks.validate_optional_report(
      Map.get(artifact, "contact_allocation_report")
    )
    |> Orbital.Campaign.Contracts.CampaignDecisionSupportValidation.validate_optional_score_term_report(
      Map.get(artifact, "score_term_report")
    )
    |> Orbital.Contacts.ContactPlanning.LinkCapacity.Checks.validate_optional_report(
      Map.get(artifact, "link_capacity_report")
    )
    |> run_artifact_checks(artifact)
  end

  defp run_artifact_checks(issues, artifact),
    do: Enum.reduce(@artifact_checks, issues, & &1.validate(&2, artifact))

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
      |> Enum.filter(&(repair_field(&1, "reason") == "activity_locked_or_approved"))
      |> Enum.map(&Map.get(&1, "id"))
      |> stable_sorted_values()

    preserved_executed_ids =
      activities
      |> Enum.filter(&(repair_field(&1, "action") == "preserved_executed"))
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

  defp repair_field(%{"repair" => %{} = repair}, key), do: Map.get(repair, key)
  defp repair_field(_activity, _key), do: nil

  defp list_or_empty(values) when is_list(values), do: values
  defp list_or_empty(_values), do: []
end
