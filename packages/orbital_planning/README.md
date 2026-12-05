# OrbitalPlanning

Operations planning and the study pipeline of the Orbital Dynamics libraries.
It depends on `orbital_core`, `orbital_astro`, `orbital_events` and `orbital_foundation` and is used by `orbital_dynamics`.

| Layer | What it holds |
|---|---|
| ops_planning | Activities and activity templates, timelines, communications, policy and authority context, maneuver review, mission plans and resource filtering, projection, state traces and summaries |
| study_pipeline | Study manifests, study runs, checkpoints, the study runner and result sets |

Modules keep the `OrbitalDynamics.*` namespace. The package's commands are
`mix orbital_dynamics.manifest.lint`, `mix orbital_dynamics.study.report` and
`mix orbital_dynamics.policy.export`; study runs that write result artifacts
(`mix orbital_dynamics.study.run`) are in `orbital_dynamics`.

Most behaviour of this package is exercised by the `orbital_dynamics` test suite,
whose tests validate study and planning output against the artifact contracts.

## Verification

```sh
mix test
mix orbital.layers
```

`mix precommit` compiles with warnings as errors, formats, checks the layering
in `layers.exs` and runs `mix test.fast`.
