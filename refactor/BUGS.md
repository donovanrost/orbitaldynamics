# Bug ledger

Append entries in the format given in AGENT_GUIDE.md. Fixed in batches after milestones (BF-* nodes).

## BUG-PRE-1: campaign planner prior-plan quality gate summaries never collected
- Node: (pre-existing) | Tags: orbital_dynamics, campaign
- Symptom: prior-plan embedded operational quality-gate summaries are effectively never collected.
- Suspected cause: packages/orbital_dynamics/lib/orbital_dynamics/campaign_planner/quality_gate_source_reports.ex:59 calls Collection.embedded(prior_plan, @summary_keys, ["prior_plan"]) but the signature is embedded(container, prefix, keys, suffix), so prefix and keys are swapped.
- Files: campaign_planner/quality_gate_source_reports.ex, campaign_planner/source_reports/collection.ex
- Status: open (scheduled for S3)

## BUG-PRE-2: three GoldenArtifactTest failures pre-exist the refactor
- Node: (pre-existing) | Tags: orbital_dynamics, test
- Symptom: 3 failures in GoldenArtifactTest on main 77094fcd (see S1 baseline for exact names).
- Status: open
