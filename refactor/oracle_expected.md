# Expected oracle changes

Every intentional change to artifact/report content, by node. tools/oracle diff treats diffs explained here as expected.

## A2: JSON null decoded as :null is encoded as null, not the string "null"
- Artifacts affected: study_results/ground_track_crossings.json (`$.run.errors.0.error.1.results.0.scan_samples.*.rate`)
- Change: `Artifact.Encoding.stringify_keys/1` maps `:null` to `nil` (JSON null); the private copies turned it into the string "null". See DEC-A2-2.
