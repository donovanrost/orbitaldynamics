#!/bin/sh
# Records the old validators' outcomes for every C5b artifact (run BEFORE deleting old code).
cd "$(dirname "$0")/../../../packages/orbital_dynamics"
rec() { # contract spec registryfile
  mod=$(grep -m1 -o 'defmodule [A-Za-z.]*' lib/orbital_dynamics/contracts/$3 | cut -d' ' -f2)
  mix run ../../refactor/scripts/C2/record_snapshot.exs "$1" "$2" HEAD "packages/orbital_dynamics/lib/orbital_dynamics/contracts/$3" "$mod" 2>&1 | tail -2
}
T=OrbitalDynamics.Timeline
rec operational_timeline_report.v1 $T.OperationalTimelineReportSpec operational_timeline_registry_contracts.ex
rec timeline_activity_approval_state.v1 $T.ActivityApprovalStateSpec timeline_activity_state_registry_contracts.ex
rec timeline_activity_lifecycle_state.v1 $T.ActivityLifecycleStateSpec timeline_activity_state_registry_contracts.ex
rec timeline_activity_status_state.v1 $T.ActivityStatusStateSpec timeline_activity_state_registry_contracts.ex
rec timeline_activity_precondition_summary.v1 $T.ActivityPreconditionSummarySpec timeline_feedback_state_registry_contracts.ex
rec timeline_activity_state.v1 $T.ActivityStateSpec timeline_feedback_state_registry_contracts.ex
rec timeline_dependency_impact_summary.v1 $T.DependencyImpactSummarySpec timeline_integrity_registry_contracts.ex
rec timeline_integrity_report.v1 $T.IntegrityReportSpec timeline_integrity_registry_contracts.ex
rec timeline_diff_report.v1 $T.DiffReportSpec timeline_diff_registry_contracts.ex
rec timeline_diff_summary.v1 $T.DiffSummarySpec timeline_diff_registry_contracts.ex
rec timeline_lifecycle_state_summary.v1 $T.LifecycleStateSummarySpec timeline_preservation_registry_contracts.ex
rec timeline_preservation_report.v1 $T.PreservationReportSpec timeline_preservation_registry_contracts.ex
rec timeline_preservation_status.v1 $T.PreservationStatusSpec timeline_preservation_registry_contracts.ex
rec timeline_publication_summary.v1 $T.PublicationSummarySpec timeline_publication_registry_contracts.ex
rec timeline_revision.v1 $T.RevisionSpec timeline_transition_registry_contracts.ex
rec timeline_transition_application_report.v1 $T.TransitionApplicationReportSpec timeline_transition_registry_contracts.ex
rec timeline_transition_application_summary.v1 $T.TransitionApplicationSummarySpec timeline_transition_registry_contracts.ex
rec approval_requirement.v1 OrbitalDynamics.Policy.ApprovalRequirementSpec approval_policy_registry_contracts.ex
rec policy_decision.v1 OrbitalDynamics.Policy.PolicyDecisionSpec approval_policy_registry_contracts.ex
rec authority_context.v1 OrbitalDynamics.AuthorityContext.ContextSpec approval_policy_registry_contracts.ex
rec maneuver_recommendation.v1 OrbitalDynamics.ManeuverReview.RecommendationSpec strategy_maneuver_registry_contracts.ex
rec maneuver_review_report.v1 OrbitalDynamics.ManeuverReview.ReportSpec strategy_maneuver_registry_contracts.ex
rec planned_activity.v1 OrbitalDynamics.Activity.PlannedActivitySpec planned_activity_registry_contracts.ex
