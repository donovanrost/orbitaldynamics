#!/usr/bin/env python3 -I
"""C5b: append the transitional `semantic_checks/2` bridge to each root spec (SPEC_GUIDE Bridging)."""
import os
LIB = "packages/orbital_planning/lib/orbital_dynamics"
C = "OrbitalDynamics.Contracts."
TL = C + "TimelineCapabilityContext.timeline_report_model_limits()"
TF = C + "TimelineCapabilityContext.timeline_feedback_report_model_limits()"
PL = C + "PolicyCapabilityContext.policy_model_limits()"
def call(mod, fn, *extra):
    args = ", ".join(("[]", "path", "artifact") + extra)
    return "%s%s.%s(%s)" % (C, mod, fn, args)
B = {
 "timeline/diff_report_spec/diff_report_spec.ex": call("TimelineDiffReportContracts", "validate", TL),
 "timeline/diff_summary_spec/diff_summary_spec.ex": call("TimelineDiffSummaryContracts", "validate", TL),
 "timeline/integrity_report_spec/integrity_report_spec.ex": call("TimelineIntegrityReportContracts", "validate", TL),
 "timeline/dependency_impact_summary_spec/dependency_impact_summary_spec.ex": call("TimelineDependencyImpactSummaryContracts", "validate", TL),
 "timeline/publication_summary_spec/publication_summary_spec.ex": call("TimelinePublicationSummaryContracts", "validate"),
 "timeline/activity_state_spec/activity_state_spec.ex": call("TimelineActivityStateContracts", "validate", TF),
 "timeline/activity_precondition_summary_spec/activity_precondition_summary_spec.ex": call("TimelineActivityPreconditionSummaryContracts", "validate", TL),
 "timeline/activity_status_state_spec/activity_status_state_spec.ex": call("TimelineActivityLifecycleStateContracts", "validate_status_state", TL),
 "timeline/activity_approval_state_spec/activity_approval_state_spec.ex": call("TimelineActivityLifecycleStateContracts", "validate_approval_state", TL),
 "timeline/activity_lifecycle_state_spec/activity_lifecycle_state_spec.ex": call("TimelineActivityLifecycleStateContracts", "validate_lifecycle_state", TL),
 "timeline/preservation_report_spec/preservation_report_spec.ex": call("TimelinePreservationContracts", "validate_report", TL),
 "timeline/preservation_status_spec/preservation_status_spec.ex": call("TimelinePreservationContracts", "validate_status", TL),
 "timeline/lifecycle_state_summary_spec/lifecycle_state_summary_spec.ex": call("TimelineLifecycleStateSummaryContracts", "validate", TL),
 "timeline/transition_application_report_spec/transition_application_report_spec.ex": call("TimelineTransitionValidation", "validate_timeline_transition_application_report"),
 "timeline/transition_application_summary_spec/transition_application_summary_spec.ex": call("TimelineTransitionValidation", "validate_timeline_transition_application_summary"),
 "timeline/revision_spec/revision_spec.ex": call("TimelineRevisionContracts", "validate"),
 "timeline/operational_timeline_report_spec/operational_timeline_report_spec.ex": call("OperationalTimelineReportContracts", "validate", TL, "&%sOperationalTimelineValidation.validate_row/3" % C),
 "policy/approval_requirement_spec/approval_requirement_spec.ex": call("ApprovalRequirementContracts", "validate", PL, C + "PolicyFieldGroups.rule_match()"),
 "policy/policy_decision_spec/policy_decision_spec.ex": call("PolicyDecisionContracts", "validate", PL, C + "PolicyFieldGroups.rule_match()"),
 "authority_context/context_spec/context_spec.ex": call("AuthorityContextContracts", "validate"),
 "maneuver_review/recommendation_spec/recommendation_spec.ex": call("ManeuverRecommendationContracts", "validate", C + "ManeuverReviewCapabilityContext.maneuver_recommendation_model_limits()"),
 "maneuver_review/report_spec/report_spec.ex": call("ManeuverReviewReportContracts", "validate", C + "ManeuverReviewCapabilityContext.maneuver_review_report_model_limits()"),
 "activity_template_catalog/template_spec/template_spec.ex": "OrbitalDynamics.ActivityTemplateCatalog.ContractChecks.validate([], path, artifact, OrbitalDynamics.Timeline.capabilities())",
 "activity/planned_activity_spec/planned_activity_spec.ex": call("PlannedActivityContracts", "validate_semantics"),
}
for rel, expr in B.items():
    p = os.path.join(LIB, rel)
    t = open(p).read()
    if "semantic_checks" in t: continue
    assert t.rstrip().endswith("end"), p
    body = t.rstrip()[:-3].rstrip()
    body += '''

  # Transitional bridge (SPEC_GUIDE, "Bridging"): the cross-field, replay and nested-contract
  # checks still live in the hand-written validator. Primitive field checks are derived above
  # and run first, so this only runs on artifacts that pass them.
  def semantic_checks(artifact, path),
    do: %s
end
''' % expr
    open(p, "w").write(body)
