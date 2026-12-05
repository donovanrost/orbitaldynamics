#!/bin/sh
# Generates the C5b spec modules (raw generator output) into orbital_planning.
set -e
cd "$(dirname "$0")/../../.."
P=packages/orbital_planning/lib/orbital_dynamics
C=refactor/scripts/C2
dump() { (cd packages/orbital_dynamics && mix run ../../$C/dump_contract.exs "$1" > /tmp/c5b.$1.json); }
gen() { # contract module dir
  python3 -I $C/schema_to_spec.py --contract /tmp/c5b.$1.json --schema packages/orbital_dynamics/schemas/$1.schema.json --module "$2" --out "$P/$3" >/dev/null
}
# pass 1: dump every registry entry (before any spec exists in planning)
if [ "$1" != "--gen-only" ]; then
  for c in operational_timeline_report approval_requirement policy_decision authority_context maneuver_recommendation maneuver_review_report planned_activity activity_template timeline_activity_approval_state timeline_activity_lifecycle_state timeline_activity_precondition_summary timeline_activity_state timeline_activity_status_state timeline_dependency_impact_summary timeline_diff_report timeline_diff_summary timeline_integrity_report timeline_lifecycle_state_summary timeline_preservation_report timeline_preservation_status timeline_publication_summary timeline_revision timeline_transition_application_report timeline_transition_application_summary; do dump $c.v1; done
fi
gen operational_timeline_report.v1 OrbitalDynamics.Timeline.OperationalTimelineReportSpec timeline/operational_timeline_report_spec
for n in activity_approval_state activity_lifecycle_state activity_precondition_summary activity_state activity_status_state dependency_impact_summary diff_report diff_summary integrity_report lifecycle_state_summary preservation_report preservation_status publication_summary revision transition_application_report transition_application_summary; do
  camel=$(python3 -I -c "import sys;print(''.join(w.capitalize() for w in sys.argv[1].split('_')))" $n)
  gen timeline_$n.v1 OrbitalDynamics.Timeline.${camel}Spec timeline/${n}_spec
done
gen approval_requirement.v1 OrbitalDynamics.Policy.ApprovalRequirementSpec policy/approval_requirement_spec
gen policy_decision.v1 OrbitalDynamics.Policy.PolicyDecisionSpec policy/policy_decision_spec
gen authority_context.v1 OrbitalDynamics.AuthorityContext.ContextSpec authority_context/context_spec
gen maneuver_recommendation.v1 OrbitalDynamics.ManeuverReview.RecommendationSpec maneuver_review/recommendation_spec
gen maneuver_review_report.v1 OrbitalDynamics.ManeuverReview.ReportSpec maneuver_review/report_spec
gen activity_template.v1 OrbitalDynamics.ActivityTemplateCatalog.TemplateSpec activity_template_catalog/template_spec
gen planned_activity.v1 OrbitalDynamics.Activity.PlannedActivitySpec activity/planned_activity_spec
