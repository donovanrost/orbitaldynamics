# Feature Set

The OrbitalDynamics feature map. This directory replaces the original
`docs/complete_feature_set.md` monolith.

Use this directory as the technical reference. See the [Ortzi design guide](../architecture/README.md)
and [architecture tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+architecture+and+scientific+foundations%22) for design work. The
[migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22)
sets priorities, holds and dependencies.

## Front matter

- [executive_summary.md](executive_summary.md)
- [product_thesis.md](product_thesis.md)
- [Engineering migration inventory](engineering_inventory.md) maps Elixir algorithms and native kernels to their target owners.
- [Shared Rust and flight research](shared_rust_and_flight.md) — product decision and pilot acceptance criteria.
- [Integrated observation review](shared_rust_gnc_review.md) — original host study criteria.
- [Guidance, estimation and wheel fault review](shared_rust_gnc_study_review.md) — earlier study criteria.
- [Navigation, receiver and force fidelity review](shared_rust_gnc_navigation_review.md) — earlier study criteria.
- [Disconnected fixed observation](shared_rust_disconnected_review.md) — containment, restart and remaining integration checks.
- [Moving observation, attitude verification and disturbance review](shared_rust_gnc_integration_review.md) — current decisions and exit criteria.

- [current_capability_snapshot.md](current_capability_snapshot.md)

## Feature completeness levels

- [completeness_levels/](completeness_levels/README.md) — six levels, from
  Level 0 (transparent astrodynamics baseline) through Level 6 (mature
  operational planning platform).
- [level5_workflow.md](level5_workflow.md) — checked machine-readable V1/V2/V3
  command, input, capability, schema-version, output-contract, and remediation
  index for the Level 5 exit workflow.

## Capability map

- [capability_map/](capability_map/README.md) — 22 capability areas covering
  astrodynamics, orbit data, propagation, environment, events, spacecraft
  modeling, ground network, activities, constraints, search, refresh, V1/V2/V3
  planning, policy, future V4+, reproducibility, validation, performance,
  Cadence boundary, developer UX, and security.
- [level5_domain_matrix.md](level5_domain_matrix.md) — evidence-backed Level 5
  readiness audit across all 22 domains, including dependency-aware delivery
  waves and product decisions.
- [level5_implementation_closeout.md](level5_implementation_closeout.md) —
  integrated implementation closeout evidence for all 22 domains, including
  the bounded D3 Orekit envelope and distinct pre-/post-D3 full-suite and
  external-acceptance boundaries.

## Strategy and process

- [v4_activation_gate_decision.md](v4_activation_gate_decision.md) — accepted
  architecture decision gating V4 activation on the Level 5 exit review.
- [Engineering guide](recommended_roadmap.md) covers architecture, verification
  and ground planning compatibility cases.
- [definition_of_feature_complete.md](definition_of_feature_complete.md) — what
  "feature complete" means for the library, LEO campaign planning, and
  scheduler-facing operational planning.
- [major_risks_and_design_principles.md](major_risks_and_design_principles.md)
- [assumptions.md](assumptions.md)
- [open_questions.md](open_questions.md)

## Appendix

- [appendix_candidate_artifacts_and_apis.md](appendix_candidate_artifacts_and_apis.md)
  — existing artifact families, candidate future artifact types, and
  candidate public APIs.
