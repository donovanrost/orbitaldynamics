# Expected oracle changes

Every intentional change to artifact/report content, by node. tools/oracle diff treats diffs explained here as expected.

## S3: BUG-PRE-1 fix (prior-plan quality-gate summary collection)
- Artifacts affected: none in the S1 corpus (oracle check shows no content diff attributable to the fix).
- Change: `prior_plan_quality_gate_summary_reports/1` now collects embedded summary reports under the `prior_plan` prefix; previously effectively never collected. Plans with a prior plan that embeds operational quality-gate summaries may now produce additional pressure sources.
- Note: `tools/oracle check` in a worktree always differs from baseline on environment-only fields (`*.path` absolute worktree paths, `git_revision`); these are not behaviour changes.
## A2: JSON null decoded as :null is encoded as null, not the string "null"
- Artifacts affected: study_results/ground_track_crossings.json (`$.run.errors.0.error.1.results.0.scan_samples.*.rate`)
- Change: `Artifact.Encoding.stringify_keys/1` maps `:null` to `nil` (JSON null); the private copies turned it into the string "null". See DEC-A2-2.
## E1: candidate-refresh execution policy names SurfaceSite
- Artifacts affected: candidate-refresh execution policy documents (`module_allowlist`, `executable_beam_digests` keys) when generated; not present in the oracle corpus (oracle shows no diff).
- Change: entry `"OrbitalDynamics.GroundStation"` becomes `"OrbitalDynamics.SurfaceSite"` (A1 later replaces module names with declared ids). BEAM digests change with any code edit.
## B2: attitude/path validation bundle hash
- Artifacts affected: `AttitudePathCheck` reports (`source_manifest_sha256`, `verified_file_sha256["export_phases.exs"]`); not in the oracle corpus (oracle shows no diff).
- Change: `priv/validation/attitude_path_orekit/export_phases.exs` aliases `MissionAnalysis.Motion` instead of `Attitude.Motion`, so its pinned SHA256 and the manifest digest changed.
## B3a: mission-analysis baseline bundle hash
- Artifacts affected: `BaselineCheck` reports (`source_manifest_sha256`, `verified_file_sha256["export_inputs.exs"]`); not in the oracle corpus (oracle shows no diff).
- Change: `priv/validation/mission_analysis_orekit/export_inputs.exs` reads `priv/studies/reference_illumination.json` (the studies moved to priv), so its pinned SHA256 and the manifest digest changed.
