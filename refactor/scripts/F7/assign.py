#!/usr/bin/env python3
"""F7: assign every orbital_planning lib file to a target package, report cross-package refs."""
import re, sys, os, collections, json
ROOT = os.environ.get("F7_ROOT", ".")
LIB = f"{ROOT}/packages/orbital_planning/lib"
P = "orbital_dynamics/"
ACT_TIMELINE = ("rows model candidate_rejection_vocabulary cadence_import_policy operational_action_policy "
    "source_window_normalization_policy integrity_annotation integrity activity_state preservation report "
    "revision_identity").split()
FILE_OVERRIDE = {
    "contracts/timeline_integrity_evidence_contracts.ex": "activity",
    "contracts/scoped_downlink_context_contracts.ex": "activity",
    "contracts/activity_context_contracts.ex": "activity",
    "contracts/activity_contracts.ex": "activity",
    "contracts/policy_field_groups.ex": "governance",
    "planning/artifact_fragments/rule_matches.ex": "governance",
    "planning/artifact_fragments/source_window.ex": "activity",
    "planning/artifact_fragments/activity_context.ex": "activity",
    "planning/artifact_fragments/diff_rows.ex": "timeline",
    "planning/artifact_fragments/operational_timeline_rows.ex": "timeline",
    "planning/artifact_fragments/protection_decision.ex": "timeline",
    "planning/artifact_fragments/transition_applications.ex": "timeline",
    "planning/artifact_fragments/transition_detail.ex": "timeline",
    "planning/artifact_catalog.ex": "catalog",
}
for n in ("branch_comparison_row","branch_event","change_field","execution_metric","scoped_context_field"):
    FILE_OVERRIDE[f"contracts/{n}_contracts.ex"] = "activity"
for n in ("lifecycle_transition","protection_decision","reconciliation_row","handoff_field"):
    FILE_OVERRIDE[f"contracts/{n}_contracts.ex"] = "timeline"
FILE_OVERRIDE["contracts/priority_override_contracts.ex"] = "contacts"
for n in ("filter_report_count","source_window_lineage","suppressed_candidate"):
    FILE_OVERRIDE[f"contracts/{n}_contracts.ex"] = "resources"
FILE_OVERRIDE["contracts/schema_contract_field.ex"] = "governance"
def pkg_of(rel):
    r = rel
    short = r[len(P):] if r.startswith(P) else r
    if short in FILE_OVERRIDE: return FILE_OVERRIDE[short]
    for n in ACT_TIMELINE:
        if short == f"timeline/{n}.ex": return "activity"
    if short.startswith("maneuver_review"): return "governance"
    if r.startswith("mix/"): return "governance"
    if r.startswith(P+"communications/downlink_link_budget"): return "link"
    if r.startswith(P+"communications/"): return "contacts"
    for k in ("policy","authority_context"):
        if r.startswith(P+k): return "governance"
    if r.startswith(P+"activity") : return "activity"
    for k in ("timeline",):
        if r.startswith(P+k): return "timeline"
    for k in ("resource_","subsystem_model"):
        if r.startswith(P+k): return "resources"
    if r.startswith(P+"maneuver_review"): return "maneuver_review"
    if r.startswith(P+"contracts/"):
        b = os.path.basename(r)
        return override.get(b) or guess(b)
    if r.startswith(P+"planning/artifact_fragments"): return override.get(os.path.basename(r)) or "fragment"
    return "??"
override = {}
def guess(b):
    for k,v in (("timeline","timeline"),("policy","governance"),("resource","resources"),("activity","activity"),
                ("contact","contacts"),("station","contacts"),("link","contacts"),("handoff","?")):
        if k in b: return v
    return "?"
files = []
for d,_,fs in os.walk(LIB):
    for f in fs:
        if f.endswith(".ex"):
            p = os.path.join(d,f); files.append(os.path.relpath(p,LIB))
if __name__ == "__main__":
    c = collections.defaultdict(list)
    for f in sorted(files): c[pkg_of(f)].append(f)
    for k,v in c.items(): print(k, len(v))
    for f in c.get("?",[])+c.get("??",[])+c.get("fragment",[]): print("  ",k,f)
