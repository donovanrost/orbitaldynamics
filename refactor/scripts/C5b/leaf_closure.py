#!/usr/bin/env python3 -I
"""C5b: closure of the leaf validator files the bridged specs call (what must move to orbital_planning)."""
import sys, os
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "C4"))
import contract_closure as c
C = "lib/orbital_dynamics/contracts/"
LEAVES = {
 "timeline": ["timeline_diff_report_contracts","timeline_diff_summary_contracts","timeline_integrity_report_contracts",
   "timeline_dependency_impact_summary_contracts","timeline_publication_summary_contracts","timeline_activity_state_contracts",
   "timeline_activity_precondition_summary_contracts","timeline_activity_lifecycle_state_contracts","timeline_preservation_contracts",
   "timeline_lifecycle_state_summary_contracts","timeline_transition_validation","timeline_revision_contracts",
   "operational_timeline_validation","timeline_capability_context"],
 "policy": ["approval_requirement_contracts","authority_context_contracts","policy_decision_contracts","policy_capability_context","policy_field_groups"],
 "maneuver": ["maneuver_recommendation_contracts","maneuver_review_report_contracts","maneuver_review_capability_context"],
 "activity": ["planned_activity_contracts"],
}
g = c.xref_graph()
for name, leaves in LEAVES.items():
    seen=set(); q=[C+l+".ex" for l in leaves]; regs=set()
    while q:
        f=q.pop()
        if f in seen: continue
        if f.endswith("registry_contracts.ex"): regs.add(f); continue
        seen.add(f); q.extend(g.get(f,[]))
    print("##", name, len(seen), "registries:", sorted(regs))
    for f in sorted(seen): print(f)
