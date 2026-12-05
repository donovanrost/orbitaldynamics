#!/bin/sh
# Moves the policy/activity fragments of the contact_allocation_report pilot spec into
# orbital_planning as shared fragments (OrbitalDynamics.Communications.SpecFragments.*).
set -e
cd "$(dirname "$0")/../../.."
S=packages/orbital_dynamics/lib/orbital_dynamics/contracts/contact_allocation_report_spec
D=packages/orbital_planning/lib/orbital_dynamics/communications/spec_fragments
for f in activity_context approval_requirements approval_rule_matches authority_context authority_context_evaluation escalations policy_decision provenance; do
  git mv $S/$f.ex $D/$f.ex
done
for f in packages/orbital_planning/lib/orbital_dynamics/communications/spec_fragments/*.ex $S/*.ex; do
  perl -pi -e 's/OrbitalDynamics\.Contracts\.ContactAllocationReportSpec\.(ActivityContext|ApprovalRequirements|ApprovalRuleMatches|AuthorityContext|AuthorityContextEvaluation|Escalations|PolicyDecision|Provenance)\b/OrbitalDynamics.Communications.SpecFragments.$1/g' "$f"
done
