# orbital_mission_analysis

The generic `OrbitalDynamics.MissionAnalysis` engine: runner, assets, requests, the model and
path-check behaviours, opportunity search, attitude, path and resource checks, scheduling and the
screening behaviours (`Screening`, `PairScreen`) that reference adapters implement. It names no
payload model, reference mission, study or validator. Moved out of `orbital_core` by node B3a and
split by B3b; modules keep the `OrbitalDynamics.*` namespace until the rename barrier
(`refactor/renames/orbital_mission_analysis.exs`).

Depends on: orbital_core (transitional, removed by E3).

Other packages built on it:

- `orbital_reflector`: the specular-reflection payload plugin (illumination model, reflected-beam check).
- `orbital_mission_reference`: the reference application (manifests, studies, mix tasks, plan revision, operations).
- `orbital_mission_verification`: the independent plan checker; depends on no engine module.
- `orbital_bench` (dev/test only): benchmarks, assessments and cross-check tests.

The `docs/mission_planning/` notes describe the whole family and stay here for now.

```sh
tools/gate orbital_mission_analysis
cd packages/orbital_mission_analysis && mix test.fast
```
