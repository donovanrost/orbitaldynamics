# Documentation

Cross-cutting documentation for the workspace: the product and feature set, and the artifact
reference that spans packages. Package-specific documentation stays in the package (for example
[mission planning](../packages/orbital_mission_analysis/docs/mission_planning/README.md) in
`orbital_mission_analysis`). For setup, the dev loop and the package map, start with the root
[README](../README.md).

## Index

- [Ortzi product architecture](architecture/README.md) covers the proposed product boundaries, design studies and experiments.

- [Engineering migration inventory](feature_set/engineering_inventory.md) maps Elixir algorithms and native kernels to their target owners.
- [Shared Rust and flight research](feature_set/shared_rust_and_flight.md) covers distributed ground execution, onboard reuse and the attitude pilot.

- [Cross-platform validation residuals](cross_platform_residuals.md) compares the pinned model and fixture runs.
- [Cross-platform checks](cross_platform_checks.md) covers time partitions, replay identity, encounter fits and loopback workers.

- [Published schemas and compatibility](schema_compatibility.md) covers offline validation and contract revisions.

- [feature_set/](feature_set/README.md): the feature map. Executive summary, product thesis,
  current capability snapshot, completeness levels, the 22-area capability map, roadmap,
  definition of feature complete, risks, assumptions and open questions.
  - [Level 5 workflow](feature_set/level5_workflow.md): the bounded V1, V2, V3 workflow and its
    checked JSON index (validated by `Mix.Tasks.OrbitalDynamics.Level5WorkflowTest` in
    `packages/orbital_dynamics`).
  - [GitHub roadmap](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22) for priorities and dependencies.
  - [Engineering guide](feature_set/recommended_roadmap.md) for architecture and acceptance cases.
- [artifacts/](artifacts/README.md): the canonical artifact reference. Examples, per-family field
  references (mission activities, result artifacts, V1 campaign plan, V2 repair, V3 strategy,
  policy bundles, candidate refresh) and compatibility checks.
- [Mission planning](../packages/orbital_mission_analysis/docs/mission_planning/README.md): the
  LEO constellation campaign planner spec, the high-fidelity mission-planning feature set and
  the toolkit spec (in `orbital_mission_analysis`).

## Conventions

- Each leaf file is self-contained enough to read standalone.
- Each directory has a `README.md` that lists its leaves with a one-line hook. Indexes are
  navigation, not summaries.
- A leaf that grew oversized is split: the named `.md` is the index and a sibling directory of
  the same stem holds the focused sub-files.
- Some tests read these files (the level 5 workflow test reads the workflow index). Moving or
  renaming a file means updating those tests and `Orbital.Workspace.TestPlan.doc_readers/0`.
