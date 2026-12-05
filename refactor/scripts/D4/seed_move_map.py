#!/usr/bin/env python3 -I
"""Seed refactor/analysis/campaign_move_map_draft.exs from campaign_file_classification.txt.

Bucket -> target for campaign_planner files; directory rules for everything else. The checker
(`campaign_split_check`) reads the written map. Edit the DRAFT here or in the .exs, then re-run
the checker.
"""
import pathlib
repo = pathlib.Path(__file__).resolve().parents[3]
cls = (repo / "refactor/analysis/campaign_file_classification.txt").read_text().splitlines()
BUCKET = {
    "objectives_scoring": "campaign", "other": "campaign",
    "strategy_branches": "replanning", "repair": "replanning",
    "pressure_risk_branches": "campaign_evidence", "replay_risk": "campaign_evidence",
    "source_reports": "campaign_evidence", "feedback": "campaign_evidence",
    "timeline_diff": "campaign_evidence",
}
lib = repo / "packages/orbital_dynamics/lib/orbital_dynamics"
files = {}
for line in cls:
    parts = line.split()
    if len(parts) < 3:
        continue
    bucket, name = parts[0], parts[2].lstrip("./")
    target = BUCKET.get(bucket)
    if not target:
        continue
    for base in ("campaign_planner", "candidate_refresh", "operator_review"):
        p = lib / base / name
        if p.exists():
            rel = f"orbital_dynamics/{base}/{name}"
            files[rel] = target
            d = rel[:-3]  # a sibling directory follows its facade file
            if (lib / base / name[:-3]).is_dir():
                files[d] = target
            break
out = ["# DRAFT module -> target map for the campaign split (D4; G1 finalises it).",
       "# Read by refactor/scripts/D4/campaign_split_check. Regenerate the `files` part with",
       "# refactor/scripts/D4/seed_move_map.py. Keys are paths under packages/orbital_dynamics/lib;",
       "# a key is a file, or a directory prefix. The longest matching key wins.",
       "# Order of the chain (an edge may only point down): campaign < campaign_evidence <",
       "# replanning < review < cadence; `dynamics` (top) may depend on all, nothing below may use it.",
       "%{",
       "  chain: [:campaign, :campaign_evidence, :replanning, :review, :cadence, :dynamics],",
       "  # Everything else under lib/ (contracts, schema, validation, ...) is :dynamics.",
       "  default: :dynamics,",
       "  paths: %{"]
rules = {
 "orbital_dynamics/access_event_result_admission": "campaign",
 "orbital_dynamics/cadence_import": "review",
 "orbital_dynamics/cadence_import/adapter.ex": "cadence",
 "orbital_dynamics/cadence_import/capability.ex": "cadence",
 "orbital_dynamics/cadence_import/consumer_conformance": "cadence",
 "orbital_dynamics/cadence_import/consumer_conformance.ex": "cadence",
 "orbital_dynamics/cadence_import/outer_admission.ex": "cadence",
 "orbital_dynamics/cadence_import.ex": "review",
 "orbital_dynamics/campaign_evidence": "campaign_evidence",
 "orbital_dynamics/campaign_planner": "campaign",
 "orbital_dynamics/campaign_planner.ex": "campaign",
 "orbital_dynamics/candidate_refresh": "campaign",
 "orbital_dynamics/candidate_refresh.ex": "campaign",
 "orbital_dynamics/candidate_refresh/operational_feedback": "campaign_evidence",
 "orbital_dynamics/candidate_refresh/operational_feedback.ex": "campaign_evidence",
 "orbital_dynamics/candidate_refresh/source_report_summary": "campaign_evidence",
 "orbital_dynamics/candidate_refresh/source_report_summary.ex": "campaign_evidence",
 "orbital_dynamics/collection_latency_objective_type": "campaign",
 "orbital_dynamics/constraint": "campaign",
 "orbital_dynamics/constraint.ex": "campaign",
 "orbital_dynamics/constraints": "campaign",
 "orbital_dynamics/operational_readiness": "review",
 "orbital_dynamics/operational_readiness.ex": "review",
 "orbital_dynamics/operator_review": "review",
 "orbital_dynamics/operator_review.ex": "review",
 "orbital_dynamics/recommendation_risk_context": "campaign_evidence",
 "orbital_dynamics/recommendation_risk_context.ex": "campaign_evidence",
 "orbital_dynamics/target_observation_objective_type": "campaign",
 "orbital_dynamics/timeline_feedback": "campaign_evidence",
 "orbital_dynamics/timeline_feedback.ex": "campaign_evidence",
 "orbital_dynamics/timeline_feedback_report": "review",
 "orbital_dynamics/timeline_feedback_report.ex": "review",
}
merged = dict(rules)
merged.update(files)  # classified planner files override the directory default
for k in sorted(merged):
    out.append(f'    "{k}" => :{merged[k]},')
out[-1] = out[-1].rstrip(",")
out += ["  },",
        "  # Module-name prefix overrides (checked before paths): module prefix => target.",
        "  modules: %{",
        '    "OrbitalDynamics.CampaignEvidence" => :campaign_evidence',
        "  }", "}", ""]
(repo / "refactor/analysis/campaign_move_map_draft.exs").write_text("\n".join(out))
print(len(files), "classified entries")
