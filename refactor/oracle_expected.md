# Expected oracle changes

Every intentional change to artifact/report content, by node. tools/oracle diff treats diffs explained here as expected.

## S3: BUG-PRE-1 fix (prior-plan quality-gate summary collection)
- Artifacts affected: none in the S1 corpus (oracle check shows no content diff attributable to the fix).
- Change: `prior_plan_quality_gate_summary_reports/1` now collects embedded summary reports under the `prior_plan` prefix; previously effectively never collected. Plans with a prior plan that embeds operational quality-gate summaries may now produce additional pressure sources.
- Note: `tools/oracle check` in a worktree always differs from baseline on environment-only fields (`*.path` absolute worktree paths, `git_revision`); these are not behaviour changes.
