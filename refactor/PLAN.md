# Package decomposition: target architecture

This is the end state the DAG in [DAG.md](DAG.md) works toward. Agents executing a node read
this file, [AGENT_GUIDE.md](AGENT_GUIDE.md) and their own node section in DAG.md.

## Why

The three-package split (`orbital_core` / `orbital_planning` / `orbital_dynamics`) left 75% of the
code in the top package. The cause is one central artifact catalogue (`contracts` + `schema`,
141K lines) that knows every artifact in every package. It pins about 250 lower-package test files
to the top, and it forces each artifact to be specified up to five times by hand.

The campaign layer is mostly a hand-written grid of about 29 report families times about 8 stages.
Mission-specific notions (Reflect mirror illumination) and vendor-specific ones (Cadence) are
built into generic layers.

## Principles

1. **A package needs a reason to exist.** Valid reasons:
   - its own consumers;
   - a heavy or optional dependency;
   - a different rate of change;
   - a plugin or adapter boundary (a mission, a vendor);
   - an independence rule the dependency graph should enforce;
   - dev/test-only status.

   Size alone is not a reason.
2. **Each artifact is declared once, beside its producer.** The primitive validator and the JSON
   Schema are *derived* from that one spec. Hand-written code is kept only for semantic
   cross-field and replay invariants.
3. **Engines are generic.** Missions, vendors and reference applications are plugins or adapters
   behind behaviours. An engine never matches on a concrete plugin module.
4. **Tests live in the package whose code they exercise.** `lib/` holds no fixtures,
   benchmarks or quality cases.
5. **No facade over everything.** Each package's modules are its API.
6. **Mechanisms before moves.** Collapse the duplication (spec-derived contracts, the lineage
   engine, shared encoding) before or while moving code, so boilerplate never crosses a package
   boundary twice.
7. **Artifact data never contains module names.** Producer, model and planner identifiers are
   declared strings, so renaming modules never changes artifact content.

## Namespaces

Package `orbital_<name>` owns the namespace `Orbital.<Name>` and everything beneath it
(e.g. `orbital_contacts` → `Orbital.Contacts.*`). The only exception is the distribution package
`orbital_dynamics`, which keeps `OrbitalDynamics`.

Until a rename barrier (R1/R2/R3 in the DAG) runs, carved packages keep their
`OrbitalDynamics.*` module names. Every carve node records its old → new module mapping in
`refactor/renames/<package>.exs`, and the barrier applies all of them in one mechanical pass.

## Target packages

"From" lists today's modules (all `OrbitalDynamics.*` unless stated). Sizes are estimates after
the planned duplication collapse.

### Kernel: no domain terms

| package | namespace | from / contents | ~size |
|---|---|---|---|
| `orbital_artifact` | `Orbital.Artifact` | `Artifact.*` (from core); the generic schema engine (`Schema.JsonDocument`, `JsonExport`, `FileLint`, `Schema.Report`, `CommonJsonSchema`); `Contracts.Registry`, `RegistryCapability`, generic `Inference`. **New:** `Spec` (a field-spec format that derives the validator and JSON Schema), `Catalog` behaviour, `Encoding` (one canonical encode_value / stringify_keys / compact_map / numeric / stable-id / canonical JSON / SHA-256). | 6K |
| `orbital_lineage` | `Orbital.Lineage` | The generic report-collection engine: one merge of `CandidateRefresh.SourceReports.Collection` and `CampaignPlanner.SourceReports.Collection`; `CandidateRefresh.SourceReportProjection` aggregation ops; projection; risk-context collection; a family-declaration behaviour. | 4K |
| `orbital_assurance` | `Orbital.Assurance` | `ModelValidation` (entries registered by each package); `Validation.ModelAcceptanceReport`, `SafetyCaseSummary`, `DependencyPolicy` | 2K |

### Astrodynamics

| package | namespace | from / contents | ~size |
|---|---|---|---|
| `orbital_foundation` | `Orbital.Foundation` | Arguments, Units, Vector3, Quaternion, Epoch, Frame, CentralBody, StateVector, OrbitElements, Trajectory, Pointing, Spacecraft, Maneuver, and `SurfaceSite` (Target and GroundStation merged) | 2.5K |
| `orbital_astro` | `Orbital.Astro` | Environment (one provider behaviour; `SphericalScene.Environment` and `FixedEnvironment` merged in), ForceModels, FrameTransform, Propagator, BatchPropagator, Propagators (scalar) plus a propagator registry, Scenario, ScenarioRunner, Application, SphericalScene, AccessGeometry, InputIntegrity | 10K |
| `orbital_propagators_nx` | `Orbital.PropagatorsNx` | TwoBodyNx, TwoBodyNxCompiled, TwoBodyExlaCpu, J2ExlaCpu. Nx is a hard dependency and EXLA optional, **only here**. | 1K |
| `orbital_events` | `Orbital.Events` | EventSearch, EventDetector, EventDetectors, EventTiming (policy only), Events catalog and products | 8K |
| `orbital_orbit_data` | `Orbital.OrbitData` | OrbitData.* (TLE/OMM/OPM/OEM, covariance, accepted planning state) | 4.5K |
| `orbital_optimization` | `Orbital.Optimization` | Search, Optimizer.* (local-search certificate) | 4.5K |

### Mission analysis

| package | namespace | from / contents | ~size |
|---|---|---|---|
| `orbital_mission_analysis` | `Orbital.MissionAnalysis` | The generic engine: runner, asset, request, model behaviour, opportunity, scheduling, attitude, path, resource, plus generic models (fixed attitude, imaging, battery, thermal, reaction wheels, solar). Fast paths are optional behaviour callbacks, with no module-identity checks. | 12K |
| `orbital_reflector` | `Orbital.Reflector` | A specular-reflection payload plugin: Models.Illumination, Path.Checks.ReflectedBeam, Path.BeamIntervals, and the illumination/reflect studies data in its priv | 1K |
| `orbital_mission_reference` | `Orbital.MissionReference` | The reference application: ReferenceMission, ReferenceResolution, RefinedScreen, J2Sampler, OrbitDesign, the `*.Reference` modules, PlanRevision, Operations, the `mission.*` mix tasks, and `studies/` in priv. **It is not the official mission format.** It may change freely while the real format emerges. | 6K |
| `orbital_mission_verification` | `Orbital.MissionVerification` | PlanValidation (the independent N-version checker), attitude_path_check, baseline_check, wheel_check, verification_baseline, and priv/validation data. It may depend only on foundation and artifact, so the graph enforces its independence from the engine. | 6K |

### Operations planning: no orbit mechanics

| package | namespace | from / contents | ~size |
|---|---|---|---|
| `orbital_governance` | `Orbital.Governance` | Policy, AuthorityContext, and one approval adapter (replacing 7 ApprovalPolicy wrappers). Rule bundles become data. | 5K |
| `orbital_activity` | `Orbital.Activity` | Activity (a core struct plus facets: contact, link/data, resource, observation, thermal/pointing), one lifecycle, `Normalize` (absorbing the `Timeline.Activity*` contexts), ActivityTemplateCatalog, ContactDirection | 7K |
| `orbital_timeline` | `Orbital.Timeline` | Timeline (Report, Integrity, Diff, Transition, Preservation, Publication, RevisionReplay), TimelineFeedback reconciliation (moved down from the top) | 8K |
| `orbital_link` | `Orbital.Link` | Communications.DownlinkLinkBudget. This is the future home of radio/antenna component models. | 1K |
| `orbital_resources` | `Orbital.Resources` | ResourceSummary, ResourceFilter, ResourceProjection, ResourceStateTrace, SubsystemModel | 7K |
| `orbital_contacts` | `Orbital.Contacts` | `GroundNetwork` (StationCalendar, reservations, holds, counteroffers, ContactFilter) and `ContactPlanning` (ContactContention, ContactAllocation, ContactIntent, CommandWindow, LinkCapacity, RelayDataPath) | 18K |

### Studies and campaign

| package | namespace | from / contents | ~size |
|---|---|---|---|
| `orbital_studies` | `Orbital.Studies` | Study, Study.Manifest (core sections plus a section-extension behaviour), StudyRunner, StudyRun, StudyCheckpoint, ResultSet, StudyResultArtifact, MissionPlan | 9K |
| `orbital_campaign_evidence` | `Orbital.CampaignEvidence` | The campaign layer's base, **below** the planners (G1): the lineage family declarations (`Families.*` collect / summary / risk, not their review and handoff rows); one operational-feedback normalization; pressure and risk (event risk indicators, strategy pressure risk, `*_replay_risk`); the pressure-branch, source-report and feedback code of `CampaignPlanner.*`; RecommendationRiskContext; candidate-refresh source-report summaries and operational feedback; provenance projection; and the objective / identifier / success-value helpers those use (about 67 files that were V1 "campaign" code, see `analysis/G1_split_report.md`). | 94K code |
| `orbital_review` | `Orbital.Review` | OperatorReview, OperationalReadiness, ManeuverReview, the generic scheduler-handoff manifest (`HandoffManifest`, today's CadenceImport minus Cadence specifics), TimelineFeedbackReport, and the per-family review and handoff row specs (`Families.*.ReviewRows` / `HandoffRows`, moved out of the evidence families). It reads artifacts and evidence only, so it sits **below** the planners, which attach review sections to their artifacts. | 30K code |
| `orbital_cadence` | `Orbital.Cadence` | A thin Cadence adapter: the adapter behaviour, consumer conformance dry-run and outer admission over the generic handoff (5 files). | 2K |
| `orbital_campaign` | `Orbital.Campaign` | CampaignPlanner V1 (build orchestration, objectives and scoring, hard feasibility, local-search selection, the V1 artifact), CandidateRefresh computation, Constraint(s), the objective types, AccessEventResultAdmission, candidate rejection. | 22K code |
| `orbital_replanning` | `Orbital.Replanning` | CampaignPlanner V2 rolling repair and V3 strategy branches, and the V2/V3 entry points that `CampaignPlanner` dispatched to (`Orbital.Replanning.repair/1`, `strategy/1`, ...). | 10K code |

Per-artifact contract modules (`OrbitalDynamics.Contracts.*`, 418 files today) follow their artifact's package: about 165 land in campaign, 187 in replanning, 53 in review, 5 in evidence and 8 stay in the top package (the aggregating validators); sizes above exclude them (see the G1 report).

### Distribution, and dev/test only

| package | namespace | from / contents |
|---|---|---|
| `orbital_dynamics` | `OrbitalDynamics` | A thin facade (`validate_artifact`, `capability_catalog`, `run_study`, …); a `Catalog` aggregating every package catalogue; schema export, lint and inference; SchemaMigrationReport; the schema/campaign/study mix tasks |
| `orbital_evidence` (`only: [:dev, :test]`) | `Orbital.Evidence` | Validation.ExternalTruth (Orekit), the event-search checks, the EventTiming Orekit contracts, a generic path-based observation extractor, reference expected values as priv JSON (replacing `Validation.ArtifactObservations` and `Validation.ReferenceFixtures`), and TestSuite (formatter, sharding) |
| `orbital_bench` (`only: :dev`) | `Orbital.Bench` | Benchmark, OperationalScale, RuntimeTelemetry, Scenario.Fixture, and the MA constellation/maintenance/scaling studies, benchmarks and quality cases |

Workspace tooling (the layers check, the package-DAG check, the gate, renames and the package
template) lives in `tools/orbital_workspace_tools`. The behaviour oracle lives in
`tools/orbital_oracle`.

The design leaves a slot for a future `orbital_components` package (the COTS catalogue with
datasheet provenance), above artifact/assurance and feeding link, resources and the
mission-analysis models.

## Allowed package dependencies

A package's direct dependencies must lie within the transitive closure of the packages listed
for it. The S2 node encodes this table as `packages.exs` and the `mix orbital.packages` check.

| package | may depend on |
|---|---|
| artifact | — |
| lineage, assurance, foundation | artifact |
| governance | activity (DEC-F7-1) |
| activity, link | foundation |
| astro | foundation, assurance |
| propagators_nx, events, orbit_data, optimization | astro |
| mission_analysis | events |
| reflector | mission_analysis |
| mission_reference | mission_analysis, reflector |
| mission_verification | foundation |
| timeline | activity, governance |
| resources | activity, governance, link |
| contacts | resources |
| studies | events, orbit_data, resources |
| campaign_evidence | contacts, lineage, orbit_data, timeline |
| review | campaign_evidence, optimization |
| cadence | review |
| campaign | campaign_evidence, optimization, review, studies |
| replanning | campaign |
| dynamics | every runtime package |
| evidence, bench | anything (dev/test only) |

## Decisions already made (2026-12-04)

- Package-aligned namespaces, applied at rename barriers.
- Cadence vocabulary becomes a neutral scheduler-handoff vocabulary with `provider: "cadence"` as
  data. Affected artifacts move to a new version (v2). Cadence becomes an adapter package.
- Separate packages for events, link and lineage. Campaign is split three ways
  (campaign / campaign_evidence / replanning).
- G1 (2026-12-05): the order is evidence <- review <- campaign <- replanning (cadence on review,
  dynamics on top), not the D4 chain campaign <- evidence <- replanning <- review <- cadence. See
  `analysis/G1_split_report.md`: review code depends only on evidence, evidence code is called by
  the V1 builders, and the family review/handoff row specs belong to review.
- ArtifactObservations and ReferenceFixtures are replaced by a generic extractor plus priv JSON
  expected values in `orbital_evidence`.
- ReferenceMission is not locked down as the official mission format.
- The workbench (`apps/orbital_workbench`) is a demo with no users. Nodes may break it; record it
  in BUGS.md with the tag `workbench`. A late optional node repairs it.
- Report and artifact shapes may change when the new shape is correct; regenerate the fixtures.
- Bugs may be introduced as long as they are documented in BUGS.md. They are fixed in batches
  after milestones.

## Out of scope (possible later work)

- Q1: put the legacy sampled event detectors (access windows, eclipses, ground-track crossings,
  target visibility) onto EventSearch.
- Q2: unify the two planning domain models (MissionAnalysis Request/Asset/scheduling versus
  Activity/Timeline/Resources).
- Q3: design the official mission definition format; it should grow out of the reference app.
