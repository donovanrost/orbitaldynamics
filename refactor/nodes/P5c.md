# P5c small leftovers
Status: DONE
## What changed
1. Smoke tests: `orbital_link/test/orbital/link/downlink_link_budget_test.exs` (8: build, determinism, margin failure, evidence_for_contact incl. stale binding, tamper validation, envelope errors, capabilities/catalogue); `orbital_cadence/test/orbital/cadence_test.exs` (4: capability, typed `invalid_artifact` before adapter delegation, bounded timeout option errors, outer admission); `orbital_contacts/test/orbital/contacts/contacts_smoke_test.exs` (9: StationCalendar overlay, CommandWindow report, ContactIdentity, catalogue). Each package's `test_helper.exs` (`ExUnit.start()`) and `mix.exs` already supported them.
2. `packages/orbital_dynamics/README.md` rewritten (1196 -> ~70 lines): role, contents, commands, tests. Verified `mix orbital.studies.run`, `orbital.study.lint`, `orbital.study.report` and `orbital_dynamics.capabilities` run from the package. Nothing in tests/tools reads this README. The dropped sections (Current Slice, Numerical Scope, Roadmap, benchmarks, demo-study flags) were pre-decomposition prose; task docs are in the task moduledocs.
3. `AvailabilityReasons`, `CollectionLatencyObjectiveType`, `ReviewServices`, `TargetObservationObjectiveType` moved to `Orbital.CampaignEvidence.Common.*` (`refactor/scripts/P5c/`); `layers.exs` common layer now lists only `common` and `feedback`.
## Gate
`tools/gate orbital_artifact`: GATE PASS, 113 steps in 435 s (after deleting stale builds).
## Tests
orbital_link 8, orbital_cadence 4, orbital_contacts 9, orbital_campaign_evidence 160, orbital_campaign 762: all passed.
## Oracle
identical to integration (399 files), 32 jobs, 0 errored.
## Out-of-scope edits
Rename-tool call-site rewrites in orbital_campaign (2 files), orbital_review (4 files), orbital_dynamics tests (2 files; P5a may also touch these dirs), campaign_evidence README.
## Follow-ups
- The cadence package cannot validate a manifest on its own: the `scheduler_handoff_manifest.v2` spec is registered by `OrbitalDynamics.SpecCatalog`, so the cadence happy-path dry-run is tested only in orbital_dynamics (`cadence_consumer_conformance_test.exs`). Moving that spec to orbital_review's catalogue would let orbital_cadence test the full dry run.
