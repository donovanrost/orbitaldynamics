# Bug ledger

Append entries in the format given in AGENT_GUIDE.md. Fixed in batches after milestones (BF-* nodes).

## BUG-PRE-1: campaign planner prior-plan quality gate summaries never collected
- Node: (pre-existing) | Tags: orbital_dynamics, campaign
- Symptom: prior-plan embedded operational quality-gate summaries are effectively never collected.
- Suspected cause: packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/quality_gate_source_reports.ex:59 calls Collection.embedded(prior_plan, @summary_keys, ["prior_plan"]) but the signature is embedded(container, prefix, keys, suffix), so prefix and keys are swapped.
- Files: campaign_planner/quality_gate_source_reports.ex, campaign_planner/source_reports/collection.ex
- Status: fixed in S3 (call is now Collection.embedded(prior_plan, "prior_plan", @summary_keys), matching sibling mission_state call). Oracle corpus unchanged by the fix.

## BUG-PRE-2: three GoldenArtifactTest failures pre-exist the refactor
- Node: (pre-existing) | Tags: orbital_dynamics, test
- Symptom: 3 failures in GoldenArtifactTest on main 77094fcd (see S1 baseline for exact names).
- Status: open

## BUG-S1-1: README study.run command for studies/mission_plan_checkout.json fails manifest validation
- Node: S1 | Tags: orbital_dynamics, [oracle]
- Symptom: `mix orbital_dynamics.study.run --manifest studies/mission_plan_checkout.json ...` raises `invalid study manifest: {:invalid_manifest, "{:activity_timeline_integrity, \"downlink_pass\", [\"missing_dependency_timeline\"]}"}`, although README.md documents the command and `study_results/mission_plan_checkout.json` is checked in. The oracle records this error in `_jobs.json` as baseline behaviour.
- Suspected cause: manifest validation gained a timeline-integrity rule after the checked-in artifact was produced.
- Files: packages/orbital_dynamics/studies/mission_plan_checkout.json
- Status: open

## BUG-S1-2: three GoldenArtifactTest regenerations differ from checked-in artifacts
- Node: S1 | Tags: orbital_dynamics, test
- Symptom: names recorded in refactor/BASELINE.md (this is BUG-PRE-2); the three tests compare the checked-in campaign, repair V2 and strategy V3 artifacts with freshly generated ones.
- Status: open (same as BUG-PRE-2; duplicated here only to point at the baseline)
