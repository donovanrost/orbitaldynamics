# Engineering architecture and verification guide

**GitHub Issues is the source of truth for the roadmap.** Begin with the
[architecture tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Ortzi+%E2%80%94+Product+architecture+and+scientific+foundations%22)
and [Ortzi design studies](../architecture/README.md). For the implementation
backlog open the [engineering migration tracker](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+in%3Atitle+%22Rust+engineering+migration+with+distributed+Elixir%2FOTP+execution%22)
and follow the domain epics to the current work. Scope, priority, holds,
dependencies and completion decisions live on those issues. The guidance
and examples below describe design constraints and verification evidence.
A capability gap or a numbered example here does not schedule work.

## Current product direction

**Review architecture before resuming migration.** The existing migration
sequence is paused. A Rust developer should be able to build
a substantial simulation, mission analysis application or disconnected autonomy
simulation from the Cargo workspace without installing Elixir or Erlang.
The distributed ground planner remains a supported product throughout.
The [inventory](engineering_inventory.md) maps actual computational callers,
existing native kernels and the parts that stay in Elixir.

| Layer | Responsibility |
| --- | --- |
| Portable Rust | Bounded GNC, estimation, spacecraft state transitions, resource accounting and autonomy decisions with explicit inputs and caller storage. |
| Host Rust | High-fidelity physics, propagation, simulation, optimization, routing and scheduling algorithms. |
| Elixir/OTP | Public APIs, distributed placement, supervision, concurrency, workflows, persistence, checkpoints, policy and evidence. |
| Phoenix | User interface, editing and visualization over those APIs. |

## How to verify a migration

1. Use the [engineering inventory](engineering_inventory.md) to scope work by
   actual callers. The workspace layout and shared rotation library are in place.
   Most of the remaining opportunity is in algorithms that still execute in Elixir.
2. Split the [domain epics](https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue+label%3Aepic+%22Rust+engineering+migration%22+in%3Atitle)
   into narrow changes with input fixtures, explicit ownership and independent
   acceptance checks. Record Elixir ports separately from extracting existing
   package-local Rust. Measure which public callers actually switch.
3. Prove the API in an external Rust program, integrate the same implementation
   behind the supported Elixir API and demonstrate local and distributed parity.
   Prefer end-to-end tasks over a new crate for each abstraction. Keep planner
   evidence, public behavior and failure handling stable.
4. Compose the migrated domains into the [standalone acceptance case](engineering_inventory.md#standalone-acceptance).
   The [downstream application](../../examples/mission_planning/README.md)
   demonstrates a battery-driven winner change, recorder loss, safe detours
   and partial delivery without a winner. Its [ground replay](../../packages/orbital_dynamics/test/mission_replay_test.exs)
   matches five cases locally and on two loopback workers including retry.
   The [combined resource application](../../examples/resource_replay_consumer/README.md)
   now checks the first electrical, temperature and playback limits on one grid.
   [Ground batches](../rust.md#combined-resource-replay) cover declared generation
   and cell feedback. Geometry-dependent feedback still needs ordered sampling.
   The [contested calendar](../rust.md#contested-calendar-replay) follows a
   shortened grant through repair and one booked debit on two loopback
   workers. Keep broader scheduling variants and physical multi-host
   measurements separate. Carry the dated clock, explicit evidence
   binding and failed-input replay into estimation and maneuver checks.
   The [ground observation update](../rust.md#ground-filter-updates)
   now supports both filter methods. [Prepared GNSS and station measurements](../rust.md#prepared-estimation-measurements)
   serve both filters and the batch estimator. The [batch iteration](../rust.md#batch-orbit-fitting)
   now computes QR, convergence and physical covariance. Retain independent
   orbit checks when using a labelled estimate downstream.

   The [propulsion application](../../examples/propulsion_consumer/src/main.rs)
   checks selected thrust, reserve allocation and refusal without debit.
   The [host budget](../rust.md#maneuver-budget-replay) uses its balance for
   a catalog-bound transfer checked by separate propagation. The
   [combined replay](../rust.md#navigation-to-maneuver-replay) takes a fresh
   recorded estimate through a bounded radius correction and reprices the
   impulse after an earlier allocation.

Independent domain reviews, fixtures and implementations can run concurrently
with separate worktrees and clear file ownership. Coordinate shared manifests,
locks and adapter changes. Serialize heavy builds, measurement and Mix tests
on a shared host. Recheck the integrated result before merging.

## Engineering delivery sequence

Use the [component progress matrix](engineering_progress.md) to check the
current implementation against the selected issue. Each stage needs a downstream Cargo case, a real ground
caller for each migrated path, an independent negative case and a matched
local and distributed replay. Record gaps and their owners before advancing.
A demonstration alone does not retire the rest of a domain.

| Focus | Evidence to collect |
| --- | --- |
| Spacecraft resources | Replay solar generation, electrical loads, battery, thermal and storage histories on one time base. Change a constraint and explain the first violated limit. |
| Propagation and environment | The [dated replay](../../examples/propagation_replay_consumer/README.md) checks visibility, eclipse and resource state on two prepared arcs. Extend production coverage to dense station dispatch, variational equations, fleet propagation and additional environmental providers with independent references. |
| Scheduling and replanning | Resolve competing spacecraft demand, shorten a grant and repair the plan while preserving commitments, service and resource balances. |
| Estimation and maneuver design | The [combined simulation](../../examples/navigation_maneuver_consumer/README.md) checks timing, uncertainty, bounds and reserve. Establish a production estimate handoff and separate uncertainty policy before using freshness to admit ground designs. |
| Disconnected autonomy | The [fixed advisory application](fixed_advisory_integration.md) checks measured control, minute navigation, resource evidence and release after simulated restart. Retain the moving study hold and address the remaining domain ports in the [progress matrix](engineering_progress.md). |

The [research decisions](shared_rust_and_flight.md#expansion-after-review)
still apply. Use supported reference cases for disconnected simulation.
Keep recommendations advisory, plant truth isolated and unapproved moving
tracking studies paused. Record the tested envelope and unresolved gaps.
Keep distributed scheduling, recovery, persistence and approvals with OTP.

## Shared Rust and flight research

The [integration review](shared_rust_gnc_integration_review.md) records scientific
prerequisites for the moving tracking and changing-field camera studies.
Those studies are paused in the implementation queue. Reopen research when it
exercises a reusable interface or resolves a specific engineering blocker.
Both studies still need positive results at matching uncertainty levels before
combined replay. Preserve supplied inputs, shadow-only authority and the
[separate adoption decision](shared_rust_and_flight.md#expansion-after-review).

The [standalone scheduler](../../examples/shared_demand_consumer/README.md)
and ground shared-demand callers now use the same bounded search. Keep
verified fleet repair, relay selection and integrated replanning separate.

## Fleet planning performance

The named capacity workload, **FleetDay-6000**, covers 6,000 spacecraft and 2,000 fixed illumination sites over one continuous day. Measure sparse requests and contested demand with partial service from multiple spacecraft. Keep the 250-second parity fixture as a regression check. The benchmark contract, proposed budgets and comparison rules live in [the performance strategy](https://github.com/donovanrost/orbitaldynamics/issues/65).

Settle the packed fleet interface and backend decision before freezing the [composable propagator API](https://github.com/donovanrost/orbitaldynamics/issues/1). Numerical capabilities should expose batch evaluation and derive detailed evidence from the same physics. Compare kernel time, data movement, evidence costs and full planner time on declared hardware.

- Drive discovery from [indexed site hits](https://github.com/donovanrost/orbitaldynamics/issues/95) and [stream trajectories and pair evidence](https://github.com/donovanrost/orbitaldynamics/issues/97).
- [Batch surviving evaluations](https://github.com/donovanrost/orbitaldynamics/issues/96) and [admit work against bounded memory and evaluation budgets](https://github.com/donovanrost/orbitaldynamics/issues/98).
- Benchmark a [shared-demand scheduler](https://github.com/donovanrost/orbitaldynamics/issues/99) with slew-feasible arcs, deterministic reservations, distributed workers and post-schedule resource replay.

## Ground planning compatibility cases

The examples below describe existing behavior and design options. Check the
corresponding GitHub issue for accepted scope and delivery status.

### 1. Typed Operational Activity And Timeline Semantics

Primary outcome:
Activities, timeline rows, deltas, locks, approvals, execution status,
dependencies, and exclusivity should move from map conventions toward reusable
APIs and validated artifacts.

Already implemented or heavily covered:

- status and approval transition helpers
- dependency and exclusivity validation and integrity summaries
- lock/approved/executed preservation helpers
- candidate rejection reports, timeline diffs, transition-application reports
  and summaries, publication summaries, and their review/import handoffs
- V2/V3 branch scoring and recommendation explanations for replayed
  timeline-integrity and timeline-publication pressure
- curated lifecycle/protection compatibility and challenge coverage, including
  timeline lifecycle-state fixtures, preservation fixtures, CandidateRefresh
  lifecycle replay, and stale derived lifecycle/protection schema guards
- an executable registry-derived coverage guard confirms all 27 current typed
  activity, command-window, rejection, lineage, lifecycle, transition, and
  timeline contracts have curated artifact reference fixtures and automatically
  scopes future matching contracts

Good next slices:

- harden one remaining downstream review/import path only when live code shows
  the artifact is not already routed

Key docs:

- [capability_map/08_mission_activities_and_timelines.md](capability_map/08_mission_activities_and_timelines.md)
- [../mission_planning/high_fidelity/04_plan_structure_and_lifecycle.md](../../packages/orbital_mission_analysis/docs/mission_planning/high_fidelity/04_plan_structure_and_lifecycle.md)

### 2. Resource And Communications Allocation Semantics

Primary outcome:
Resource summaries, station calendars, contact filters, contention reports, and
provider reservations should become explicit enough for operator review and
quality gates.

Already implemented or heavily covered:

- reserved/unavailable/reduced-capacity evidence and precedence reports
- same-station contention, allocation, and reservation pressure summaries
- storage/downlink roll-forward and zero-effect audit rows for terminal or
  approval-rejected selected activities
- [V2 repair objectives](../rust.md#repair-objectives) now run in host
  Rust. [Replacement ranking](../rust.md#replacement-ranking) evaluates
  eligible alternatives in host Rust. OTP filters candidates and records
  each decision before preparing the next set.
- V2 repair scoring and score-term reports apply selected link-capacity
  shortfall and selected station-calendar pressure as explicit normalized
  risk-weight penalties without penalizing unselected affected contacts
- V2 replacement ranking projects link capacity across already repaired and
  remaining planned activities, applying the same calibrated selected-shortfall
  unit within semantic candidate-diff priority tiers and retaining the exact
  positive shortfall on pressured alternatives
- V2 replacement ranking internalizes the same calibrated repair-time
  station-calendar pressure within semantic candidate-diff priority tiers,
  aligning selection with the final repair objective without hard suppression
- V2 replacement ranking and final scoring also apply that calibrated unit to
  exact viable reduced-capacity rows from candidate-refresh contact-allocation
  evidence, while keeping nonmatching/unselected rows neutral and deduplicating
  matching live station-calendar pressure; ranking rows expose stable ordered
  allocation/calendar source paths without adding empty provenance to nominal
  candidates
- V2's generic selected resource-projection penalty covers every emitted
  storage, downlink, battery, thermal-margin, availability, and activity-
  compatibility projection risk
- V2 replacement ranking projects alternatives against canonical candidate-
  refresh resource summaries and internalizes the same calibrated per-risk
  units within semantic candidate-diff priority tiers while retaining the exact
  risk indicators on pressured alternatives
- runtime and exported `campaign_repair.v3` schemas validate replacement-
  ranking envelopes, rows, optional pressure evidence, row/rank uniqueness, and
  selected-candidate consistency without closing unrelated repair metadata
- runtime ranking validation also pins score arithmetic, semantic-diff priority,
  nonzero-penalty evidence presence, and priority/score ordering so internally
  contradictory explanations cannot pass as valid V2 repair handoffs; current
  contact-intent rows are additionally reconciled to exact embedded source
  identities and risk weight while all-prechange rankings remain compatible,
  and station-pressure rows are reconciled to exact allocation/calendar
  candidate identities, ordered source paths, and risk weight; link-capacity
  penalties are pinned to one risk-weight unit exactly when positive projected
  shortfall evidence is present; resource-projection penalties are recomputed
  from each row's embedded risk-indicator count and the enclosing risk weight;
  schedule churn is replayed from source/candidate start times and both schedule
  penalties are pinned to policy weights; semantic-diff matches are replayed
  from exact source ID/window and replacement-candidate links; candidate IDs and
  values are pinned to exactly one embedded source candidate row; and the
  selected row is reconciled to the enclosing repaired activity and optional
  source/replacement timeline handoff identities
- runtime and exported V2 contracts require numeric aggregate score terms;
  runtime validation pins their sum and optional score-term report repair model,
  embedded policy/source assumption, sorted rows, source-plan row identities,
  values, rank/selection, and timeline score to the enclosing repair artifact,
  and reconciles any contact-intent penalty to unique pressured downlink IDs in
  the repaired activities; a present aggregate activity score is recomputed
  from those repaired activities with producer-equivalent numeric/default-zero
  handling, while present churn and movement terms are reconciled to repair
  actions, activity churn seconds, and their embedded policy weights; present
  link-capacity and resource-projection penalties are reconciled to the final
  selected-shortfall status, shared source-report risk count, and `risk_weight`;
  CandidateRefresh diff, freshness, and budget penalties are reconciled through
  shared producer/runtime counts against their embedded source reports;
  operational-readiness and quality-gate penalties are reconciled through shared
  source-row expansion and reviewability classifiers; contact/resource-filter
  and candidate-rejection penalties are reconciled to shared suppression or
  rejection counts and embedded report fallbacks; contact-allocation pressure is
  reconciled through shared normalized unusable-row and status-summary counts
- an optional V2 repair objective-tradeoff report is pinned to its enclosing
  single repaired timeline: repair model, score-term keys, policy, source plan,
  score, zero delta, score terms, and repaired activity identity/count
- optional V2 constraint reports are declared as direct nested contracts and
  receive standalone row/count/status/model-limit validation plus exact repair
  model, constraint-model assumption, and constraint-source identity checks
- optional V2 contact-allocation reports are declared as direct nested
  contracts and receive the complete standalone allocation/nested-contention
  validation plus exact `campaign_repair.activities` source identity
- optional V2 timeline-transition reports receive complete nested validation;
  runtime reconciliation pins repair source, repaired-activity count, and
  selected/review-required summaries to enclosing repair metadata
- optional V2 command-window reports are declared as direct nested contracts
  and receive standalone row/count/approval/dependency/identity validation plus
  exact repaired-activity source and source-assumption checks
- V2 candidate-refresh source freshness contributes one explicit normalized
  risk-weight penalty for a stale or unknown report, aligned with its
  review/import gate and V3 refresh-freshness pressure semantics
- V2 candidate-refresh diff evidence contributes one aggregate normalized
  risk-weight penalty when the shared V3 replay classifier finds diff pressure,
  without multiplying the score effect by report row count
- V2 candidate-refresh contact-intent evidence contributes one normalized
  risk-weight penalty per unique pressured downlink contact selected in the
  repaired activities, using the shared V3 exact-identity classifier while
  keeping unrelated, duplicate, non-downlink, and review-only rows neutral;
  replacement ranking applies the same calibrated unit to each exact pressured
  alternative and exposes sorted unique pressure statuses without multiplying
  duplicate or multi-status evidence
- provider counteroffer, reservation-hold, reservation-expiration, plan-impact,
  and review/import handoff artifacts
- contact-intent and capacity-pack direction routing in allocation and
  CandidateRefresh replay
- candidate-refresh challenge fixture coverage for contradictory
  provider-calendar, station-reservation, and contact-allocation evidence
- V3 recommendation review/import handoffs recover normalized resource-filter
  availability booleans, all five margin value/threshold pairs, and operator-
  training counts/roles; all 27 identity, timing, status, value, and provenance
  fields must stay source exact across direct and review-derived Cadence rows
- V3 resource-margin review/import handoffs require all 22 identity, margin,
  threshold, timing, review, and provenance fields to stay source exact across
  direct and review-derived Cadence rows
- V3 resource-projection review/import handoffs require all 37 availability,
  degradation, compatibility, margin, projected-pressure, identity, demand,
  timing, routing, and provenance fields to stay source exact across direct and
  review-derived Cadence rows
- V3 approval-boundary review/import handoffs require all 14 policy, status,
  authority, operator-action, execution-boundary, and provenance fields to stay
  source exact without granting approval or execution authority
- V3 relay-data-path review/import handoffs require all 32 route, spacecraft,
  custody, latency, capacity, aggregate, safety-assumption, and provenance
  fields to stay source exact across direct and review-derived Cadence rows
- V3 maneuver-execution-uncertainty review/import handoffs require all 25
  identity, covariance, delta-v, threshold, timing, review, and provenance
  fields to stay source exact without granting maneuver execution authority
- V3 execution-success-feedback review/import handoffs require all 38 command
  and maneuver identity, realized-result, success-factor, transition, mismatch,
  review, and provenance fields to stay source exact
- V3 timeline-dependency-impact review/import handoffs require all 19
  dependency, exclusivity, impact, operator-action, identity, and provenance
  fields to stay source exact across direct and review-derived Cadence rows
- V3 timeline-publication review/import handoffs require all 29 publication,
  invalidation, diff, dependency-impact, safety-assumption, identity, and
  provenance fields to stay source exact without publication authority
- V3 timeline-lifecycle-state review/import handoffs require all 34 lifecycle
  status, count, transition, review, identity, safety-assumption, and provenance
  fields to stay source exact without lifecycle-application authority
- V3 operational-feedback review/import handoffs require all 77 contact,
  observation, station-throughput, realized-result, identity, transition,
  review, and provenance fields to stay source exact without execution authority
- V3 activity-lifecycle-state review/import handoffs require all 38 currently
  emitted identity, transition, status, approval, protection, review,
  safety-assumption, and provenance fields to stay source exact; invalid-input
  reasons remain outside the registry until live evidence emits them
- V3 timeline-preservation review/import handoffs require all 25 currently
  emitted identity, protection, affected-activity, review, safety-assumption,
  and provenance fields to stay source exact without preservation authority
- V3 activity-precondition review/import handoffs require all 26 currently
  emitted dependency, exclusivity, duplicate-edge, overlap, review,
  safety-assumption, identity, and provenance fields to stay source exact
  without precondition-evaluation authority
- V3 timeline-integrity review/import handoffs require all 17 currently emitted
  issue, dependency, exclusivity, review, identity, and provenance fields to
  stay source exact without integrity-remediation authority
- V3 validation-refresh review/import handoffs require all 81 currently emitted
  model-acceptance, schema-validation, safety-case, refresh-budget, freshness,
  review, identity, and provenance fields to stay source exact without model
  acceptance, remediation, or refresh-execution authority
- an executable V3 recommendation-context coverage guard accounts for all 962
  declared fields across 30 families, rejects missing, unexpected, duplicate,
  stale-exclusion, or registered-exclusion drift, and pins the nine currently
  non-emitted selected-fixture fields
- an executable registry-derived coverage guard confirms all 33 current
  resource/contact/station/link/provider contracts have curated artifact
  reference fixtures and automatically scopes future matching contracts

Good next slices:

- assess remaining candidate-specific contact/resource pressure for safe use in
  ranking or branch score explanations

Key docs:

- [capability_map/07_ground_network_and_communications_planning.md](capability_map/07_ground_network_and_communications_planning.md)
- [capability_map/06_spacecraft_and_payload_modeling.md](capability_map/06_spacecraft_and_payload_modeling.md)
- [../mission_planning/high_fidelity/06_operational_concerns.md](../../packages/orbital_mission_analysis/docs/mission_planning/high_fidelity/06_operational_concerns.md)

### 3. Quality Gates And Operational Readiness

Primary outcome:
scheduler-facing outputs should clearly say whether they are importable,
review-only, analysis-only, or blocked, and why.

Already implemented or heavily covered:

- `quality_gate_report.v2`
- `operational_readiness_report.v2`
- not-for-execution, analysis-only, review-only, import-eligibility, and
  execution-boundary summaries
- quality-gate and readiness rows in operator-review and scheduler-handoff packages
- V3 branch score terms and recommendation evidence for replayed
  operational-readiness, quality-gate, and import-readiness pressure
- CandidateRefresh exact-identity filtering for schema-valid blocked
  `planned_activity.v2` quality-gate and operational-readiness reports, with
  deterministic source-specific candidate-rejection review/import evidence and
  compact, malformed, nonmatching, wrong-type, and nonblocked inputs kept
  provenance-only
- an executable registry-derived coverage guard confirms all 16 current
  readiness, quality, import-readiness, model-acceptance, schema-validation, and
  safety-case contracts have curated artifact reference fixtures and
  automatically scopes future matching contracts

Good next slices:

- add stale-but-plausible readiness/input challenge fixtures
- harden schema-validation or compatibility checks for one readiness/quality
  family that lacks exact reference evidence
- assess another readiness or quality-gate selection effect only when live
  evidence carries an equally explicit candidate or resource identity

Key docs:

- [capability_map/17_reproducibility_artifacts_and_audit.md](capability_map/17_reproducibility_artifacts_and_audit.md)
- [capability_map/20_cadence_boundary_and_integration_artifacts.md](capability_map/20_cadence_boundary_and_integration_artifacts.md)
- [../mission_planning/high_fidelity/12_operational_readiness.md](../../packages/orbital_mission_analysis/docs/mission_planning/high_fidelity/12_operational_readiness.md)

### 4. Branch-Local Candidate Refresh Depth

Primary outcome:
More mission-state, realized-feedback, source-report, and branch-assumption
changes should produce executable `candidate_refresh.v2` requests and preserve
their explanations through repair, strategy, and operator review.

Good next slices:

- add one new source-report replay path only after verifying it is missing in
  live code
- preserve one more candidate-diff reason through V2/V3 when the current
  operator-review/import path drops it
- convert one replayed resource/contact/readiness pressure signal that is still
  missing from score terms into planner-visible branch scoring
- consolidate repeated branch-refresh helper logic after a focused duplication
  map identifies a small safe extraction

Key docs:

- [capability_map/11_planning_state_refresh_and_opportunity_generation.md](capability_map/11_planning_state_refresh_and_opportunity_generation.md)
- [capability_map/13_v2_rolling_repair.md](capability_map/13_v2_rolling_repair.md)
- [capability_map/14_v3_strategy_orchestration.md](capability_map/14_v3_strategy_orchestration.md)

### 5. Validation, Compatibility, And Challenge Fixtures

Primary outcome:
New public artifact behavior should be protected by schema exports, golden
fixtures, interoperability checks, and challenge tests for unsafe but plausible
inputs.

Already implemented or heavily covered:

- a global registry-derived guard requires curated fixtures for all 120
  non-bootstrap artifact contracts, rejects fixture model IDs without a live
  contract, and keeps the self-describing fixture-report contract as the sole
  explicit bootstrap exclusion
- runtime V1 validation checks numeric ranked-timeline score explanations and
  pins optional score-term report rows to their enclosing rank, scenario, term,
  value, timeline score, and selection; exported score-term values are numeric
- ranked V1 timelines require exported numeric activity-score and activity-
  count-penalty aggregates; runtime reconciles timeline score to those terms plus
  the producer's optional objective/pressure adjustments without double-counting
  component or count explanations
- V1 activity-score and activity-count-penalty aggregates are reconciled to
  nested activity scores, selected count, and the declared scoring-policy penalty
- exported V1 ranked score terms require nonnegative integer observation/contact
  counts reconciled to nested activities with the producer's exact classifiers
- exported V1 ranked target/contact/eclipse component terms are required and
  reconciled to nested activity-term sums without entering the aggregate twice
- runtime V1 validation also preserves the producer's descending timeline score
  order and deterministic ascending scenario tie-break; this adjacent-row rule
  remains executable because JSON Schema does not express the comparison
- ranked V1 scenario rows are unique and own all nested activity scenario IDs,
  preserving the producer's scenario-group boundary while allowing empty rows;
  these cross-row/cross-field comparisons remain executable contracts
- optional V1 objective-tradeoff rows are reconciled with their enclosing
  ranked timelines, including selected-score deltas, term maps, selected counts,
  and activity identities
- V1 score-term and objective-tradeoff reports are declared as optional direct
  nested contracts in the exported campaign-plan schema
- V1 target commitments are exported as typed inline rows and reconciled with
  candidate, selected-activity, and objective-satisfaction evidence
- V1 generation time is typed as a date-time and exact plan identity is derived
  from the enclosing study ID and generation timestamp
- required V1 assumptions pin the current builder/selector/filter/Cadence
  boundary identifiers and type the constraint/scoring-policy maps
- required V1 provenance keys preserve nullable direct-plan evidence while
  typing non-null run/manifest/revision/propagator values and manifest SHA-256
- V1 runtime/export contracts reject non-string, blank, and duplicate warning
  evidence without freezing the warning vocabulary
- required V1 planning-horizon objects type optional positive duration/cadence,
  require duration for cadence, and bound core schedule rows when duration is
  declared
- selected, candidate, and ranked V1 activities require numeric non-negative
  duration evidence, with runtime reconciliation against each start/end interval
- selected, candidate, and ranked V1 activities require numeric score/term
  evidence, with each activity score reconciled to its numeric term sum
- ranked V1 activity snapshots exactly match their candidate rows, and top-level
  selected snapshots exactly match the first ranked timeline
- stable V1 candidate activity IDs are unique across the candidate collection,
  and selected IDs are unique within each ranked timeline; runtime owns the
  property-key rule that structural JSON Schema cannot express
- V1 candidate rows preserve ascending scenario/start/ID order and ranked
  activity rows preserve ascending start/ID order through executable adjacent-
  row checks
- selected, candidate, and ranked V1 activities require matching stable outer
  and nested source-window IDs for producer-window lineage
- current V1 activity kinds conditionally reconcile nested source-window family
  to target visibility or ground-station access while future kinds remain open
- V1 proposed contacts are reconciled to candidate-derived normalized snapshots
  for count, order, and producer fields while compatible enrichment remains open
- V1 contact intents are reconciled to policy-independent candidate-derived base
  snapshots while optional validated approval-policy annotations remain open
- selected, candidate, and ranked V1 activity types are nonblank strings while
  retaining an extensible vocabulary
- selected, candidate, and ranked V1 activities require typed scheduler-handoff
  identity with external IDs reconciled to activity IDs
- current V1 activity kinds conditionally reconcile their scheduler handoff type to
  observation, command, or contact dispatch while future kinds remain open
- downlink, command, tracking, and health-check V1 activities conditionally
  require stable ground-station identity and exact activity-type direction
- those current contact-family activities also conditionally pin their nested
  Cadence adapter schema to `proposed_contact.v2`
- optional V1 optimizer metadata is reconciled with enclosing candidate,
  selected-activity, ranked-timeline, constraint, scoring-policy, and objective
  evidence; the required ranking explanation is nested and typed
- embedded V1 constraint reports are declared as direct nested contracts and
  receive standalone row/count/status/model-limit validation plus exact campaign
  model/source context checks
- embedded V1 contact-allocation reports are declared directly and receive the
  standalone allocation/nested-report validation plus exact campaign candidate
  source checking
- embedded V1 scheduler handoff manifests are declared directly and receive the
  standalone manifest/row/count/no-write validation plus exact containing-plan
  source identity checks
- embedded V1 command-window reports are declared directly and receive the
  standalone row/count/model-limit validation plus exact selected-activity
  source and no-command-execution boundary checks
- embedded V1 contact-filter and station-calendar reports are declared as
  optional direct nested contracts while retaining their existing executable
  campaign validation

Good first slices:

- model acceptance report
- safety-case report summary
- interoperability fixture for one artifact family
- stale-but-plausible input challenge test
- contract migration/deprecation report

Key docs:

- [capability_map/18_validation_and_verification.md](capability_map/18_validation_and_verification.md)
- [../mission_planning/high_fidelity/11_verification_and_validation.md](../../packages/orbital_mission_analysis/docs/mission_planning/high_fidelity/11_verification_and_validation.md)
- [../artifacts/compatibility_checks.md](../artifacts/compatibility_checks.md)

## Long-Term Direction

As domain migrations establish the required inputs and constraints, consider the following work.

- add high-fidelity subsystem model contracts
- extend battery and storage fidelity beyond the migrated models
- add calibrated mission-specific model support
- add external simulator/reference-tool adapters behind contracts
- add stronger optimizer/search methods only after constraints are concrete
- expand beyond LEO only after the LEO operational loop is useful

## What Not To Do Yet

- do not implement Cadence database, UI, approval workflow, or command execution
- do not claim higher validation maturity than current evidence supports
- do not add opaque optimizer behavior before constraints and resources are
  explainable
- do not read or edit every documentation file for a narrow implementation
  slice
