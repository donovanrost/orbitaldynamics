# Expected oracle changes

Every intentional change to artifact/report content, by node. tools/oracle diff treats diffs explained here as expected.

## E1: candidate-refresh execution policy names SurfaceSite
- Artifacts affected: candidate-refresh execution policy documents (`module_allowlist`, `executable_beam_digests` keys) when generated; not present in the oracle corpus (oracle shows no diff).
- Change: entry `"OrbitalDynamics.GroundStation"` becomes `"OrbitalDynamics.SurfaceSite"` (A1 later replaces module names with declared ids). BEAM digests change with any code edit.
