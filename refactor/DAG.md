# Package decomposition: work DAG

Each node is executed by one Sonnet agent following [AGENT_GUIDE.md](AGENT_GUIDE.md) toward
[PLAN.md](PLAN.md). The orchestrator (an Opus session) schedules nodes, merges branches, reviews
design gates and triages milestones.

## Orchestration protocol

- **Branches.** Integration branch: `decomp/integration`, created from `main` at the start. Node
  branch: `decomp/<NODE-ID>`, in its own worktree, created from `decomp/integration` once every
  dependency has been merged.
- **Ready rule.** A node is ready when all its dependencies are merged. Run at most ~6 nodes
  concurrently.
- **Merge.** The orchestrator merges a finished node with `--no-ff` in completion order.
  - Trivial conflicts (sorted lists, mix.exs deps) are resolved by hand.
  - Otherwise the node is replayed on the new base using its committed
    `refactor/scripts/<NODE-ID>/`, or re-run.
- **◆ Review gate (C2, D1, G1).** These are design nodes; their dependents fan out wide. The
  orchestrator reviews the design (and may send the agent back) before any dependent starts.
- **■ Barrier (R1, R2, R3, F2a, F2c, F8).**
  - Renames and cross-cutting rewrites touch most of the tree.
  - Drain all in-flight nodes, run the barrier alone, then resume.
- **Milestones (M0–M4).**
  - Full test suites run on a snapshot of `decomp/integration`. Milestones are not barriers:
    other nodes may proceed while they run.
  - Failures are triaged into BUGS.md. The orchestrator then schedules a **BF-n** bug-fix batch
    (a node whose scope is a list of bug ids) when worthwhile.
- **Status.** PARTIAL and BLOCKED reports go back to the orchestrator. It either re-scopes a
  follow-up node or unblocks the node and re-runs it.
- **Done.** After M4 and the final BF batch, `main` is fast-forwarded to `decomp/integration`
  (with user confirmation). Nothing is ever pushed.

Size: **S** < half a session · **M** about one session · **L** a long session ·
**XL** split before running if the agent reports running out of room.

## Graph

```mermaid
flowchart TD
  subgraph P0[Phase 0 · setup]
    S1[S1 baseline + oracle · M0]; S2[S2 workspace tooling]; S3[S3 groundwork]
  end
  subgraph P1[Phase 1 · kernel, astro, mission]
    A1[A1 declared identifiers]; A2[A2 shared encoding]; B1[B1 Nx package]; E1[E1 astro consolidation]
    B2[B2 MA de-hardcoding]; B3a[B3a MA out of core]; B3b[B3b split MA family]
    C1[C1 orbital_artifact]; C2{{C2 spec format ◆}}; C3[C3 package catalogues]
    E3[E3 dissolve core]; E4a[E4a orbit_data]; E4b[E4b optimization]; E4c[E4c assurance]; E5[E5 studies]
    R1[[R1 rename ■]]; M1([M1 full suites])
  end
  subgraph P2[Phase 2 · contracts + lineage]
    C4[C4 untangle contract helpers]
    C5a[C5a specs core]; C5b[C5b specs timeline/policy/activity]; C5c[C5c specs contacts]; C5d[C5d specs resources]
    C5e[C5e specs refresh]; C5f[C5f specs campaign]; C5g[C5g specs review/handoff]
    C6[C6 delete schema machinery]; C7[C7 evidence package]
    D1{{D1 lineage engine ◆}}; D2a[D2a collect]; D2b[D2b summary]; D2c[D2c provenance]; D2d[D2d risk]
    D2e[D2e feedback]; D2f[D2f review/handoff rows]; D3a[D3a pressure]; D3b[D3b timeline_diff]
    D3c1[D3c1 CP residue]; D3c2[D3c2 CR residue]; D3c3[D3c3 OR/CI residue]; D4[D4 back-edges]; M2([M2 full suites])
  end
  subgraph P3[Phase 3 · ops planning]
    F1[F1 lifecycle + normalize]; F2a[[F2a activity facets ■]]; F2b1[F2b1 ops consumers]; F2b2[F2b2 studies consumers]
    F2b3[F2b3 campaign consumers]; F2c[[F2c drop compat ■]]; F3[F3 timeline]; F4[F4 governance]; F5[F5 contacts]; F6[F6 resources]
    F7[F7 carve ops packages]; F8[[F8 neutral handoff ■]]; R2[[R2 rename ■]]; M3([M3 full suites])
  end
  subgraph P4[Phase 4 · campaign + top]
    G1{{G1 campaign split ◆}}; G2[G2 carve campaign x3]; G3[G3 carve review + cadence]; G4a[G4a thin top]
    G4b1[G4b1 retarget tests astro]; G4b2[G4b2 retarget tests ops]; G4b3[G4b3 retarget tests campaign]
    G5[G5 workbench optional]; R3[[R3 rename ■]]; M4([M4 final])
  end
  S1-->S3
  S2-->A1; S3-->A1; S2-->A2; S2-->B1; S2-->E1
  E1-->B2; B2-->B3a; B1-->B3a; B3a-->B3b
  A1-->C1; A2-->C1; C1-->C2; C2-->C3
  B3b-->E3; C1-->E3; E1-->E3; B1-->E3
  E3-->E4a; E3-->E4b; E4a-->E4c; E4b-->E4c; E4c-->E5
  E5-->R1; C3-->R1; A1-->R1; R1-->M1
  R1-->C4; C4-->C5a; C4-->C5b; C4-->C5c; C4-->C5d; C4-->C5e; C4-->C5f; C4-->C5g
  C5a-->C6; C5b-->C6; C5c-->C6; C5d-->C6; C5e-->C6; C5f-->C6; C5g-->C6; C6-->C7
  R1-->D1; D1-->D2a; D2a-->D2b; D2b-->D2c; D2c-->D2d; D1-->D2e; D1-->D3b
  D2d-->D2f; D2e-->D2f; C5g-->D2f; D2d-->D3a
  D2f-->D3c1; D3a-->D3c1; D3b-->D3c1; D2f-->D3c2; D3a-->D3c2; D2f-->D3c3; D3a-->D3c3
  D3c1-->D4; D3c2-->D4; D3c3-->D4
  C7-->M2; D4-->M2
  C6-->F1; F1-->F2a; F2a-->F2b1; F2a-->F2b2; F2a-->F2b3; D4-->F2b3
  F2b1-->F2c; F2b2-->F2c; F2b3-->F2c
  F2c-->F3; F2c-->F4; F4-->F5; F4-->F6
  F3-->F7; F5-->F7; F6-->F7; F7-->F8; D4-->F8; F8-->R2; R2-->M3
  R2-->G1; G1-->G2; G2-->G3; G3-->G4a; G4a-->G4b1; G4a-->G4b2; G4a-->G4b3; G4a-->G5
  G4b1-->R3; G4b2-->R3; G4b3-->R3; R3-->M4
```

## Waves (indicative; the ready rule governs)

| wave | runnable together |
|---|---|
| 0 | S1 ∥ S2 → S3 |
| 1 | A1 ∥ A2 ∥ B1 ∥ E1 |
| 2 | B2 ∥ C1 |
| 3 | B3a ∥ C2◆ |
| 4 | B3b ∥ C3 |
| 5 | E3 → (E4a ∥ E4b) → E4c → E5 |
| 6 | R1■ → M1 (+ BF-1) |
| 7 | C4 ∥ D1◆, then D2e ∥ D3b |
| 8 | C5a–g (7 parallel) ∥ D2a→D2b→D2c→D2d ∥ D3a |
| 9 | C6 ∥ D2f, then C7 ∥ D3c1 ∥ D3c2 ∥ D3c3 |
| 10 | F1 (needs C6) ∥ D4 → M2 (+ BF-2) |
| 11 | F2a■ → F2b1 ∥ F2b2 ∥ F2b3 → F2c■ → F3 ∥ F4 → F5 ∥ F6 → F7 → F8■ → R2■ → M3 (+ BF-3) |
| 12 | G1◆ → G2 → G3 → G4a → G4b1 ∥ G4b2 ∥ G4b3 (∥ G5) → R3■ → M4 (+ BF-4) |

The critical path is about 30 nodes long:
S2 → E1 → B2 → B3a → B3b → E3 → E4a → E4c → E5 → R1 → C4 → C5* → C6 → F1 → F2a → F2b* → F2c →
F4 → F5 → F7 → F8 → R2 → G1 → G2 → G3 → G4a → G4b* → R3 → M4.

## Paths used below

- `core` = `packages/orbital_core/lib/orbital_dynamics`
- `plan` = `packages/orbital_planning/lib/orbital_dynamics`
- `top` = `packages/orbital_dynamics/lib/orbital_dynamics`
- Module names are written without the `OrbitalDynamics.` prefix.

---

# Phase 0: setup

## S1: Baseline and behaviour oracle · M · deps: none
**Goal:** know exactly what passes today, and give every later node a fast behaviour diff.
1. Run the full suite (`mix test`, the default tags) in `packages/orbital_core`,
   `packages/orbital_planning`, `packages/orbital_dynamics` and `apps/orbital_workbench`.
   Record wall time and the exact failing tests in `refactor/BASELINE.md`. This is **M0**.
   Name the 3 known GoldenArtifactTest failures (BUG-PRE-2).
2. Build `tools/orbital_oracle`: a small mix project that path-depends on
   `packages/orbital_dynamics`, plus a wrapper script `tools/oracle`.
   - `tools/oracle generate <dir>` deterministically regenerates every checked-in artifact:
     - the JSON-schema bundle (`packages/orbital_dynamics/schemas/`, via its export task);
     - every `packages/orbital_dynamics/study_results/*.json`, through the code path that
       produces or compares it (find it via GoldenArtifactTest and the mix tasks);
     - `Schema.validation_report/1` output for each of those artifacts;
     - a fast deterministic subset of the `mix orbital_dynamics.mission.*` runs over
       `packages/orbital_core/studies`;
     - any fast deterministic campaign run.
   - `tools/oracle diff <a> <b>` canonicalises JSON (sorted keys; float comparison with a
     configurable relative tolerance, default 1e-12) and prints a per-file, per-path summary.
   - Drive the code only through public functions and mix tasks, and list the entry points in
     `tools/orbital_oracle/README.md`, because the rename barriers must update them.
3. Generate the baseline into `$ORBITAL_ORACLE_HOME/baseline`.
   - `ORBITAL_ORACLE_HOME` defaults to `/Users/donovanrost/.herdr/worktrees/ex-orbital-dynamics/worktree-some-more-refactoring/.oracle`, a gitignored folder in the orchestrator's
     checkout that every worktree can reach.
   - Target under 5 minutes. If it takes longer, add `--quick` (a subset under 2 minutes) and
     document both.
   - Generate twice and diff the two runs to prove determinism. Exclude volatile fields
     explicitly (DECISIONS).

**Done when** BASELINE.md is complete, generation and diff work, the two runs diff to nothing,
and runtimes are recorded.

## S2: Workspace tooling · M · deps: none
1. Create `tools/orbital_workspace_tools` (a mix project). Each package adds it as
   `{:orbital_workspace_tools, path: ..., only: [:dev, :test], runtime: false}`.
2. Move `Mix.Tasks.OrbitalDynamics.Layers` (core `lib/mix/tasks/orbital_dynamics.layers.ex`)
   there as `mix orbital.layers`, with the same semantics. Update every package's `precommit`
   alias and delete the old task.
3. Create `packages.exs` at the repo root, encoding the allowed-dependency table in PLAN.md, plus
   the three current packages as `legacy` entries allowed today's edges.
   - Add `transitional: [{dep, "removed by <NODE-ID>"}]` entries for temporary edges during the
     carve, e.g. `orbital_studies → orbital_planning` until F7.
   - `--strict` fails while any transitional or legacy entry remains (M4 runs it).

   Then add `mix orbital.packages`:
   - it reads every package's mix.exs path deps;
   - it fails on a disallowed dependency or a cycle;
   - it warns on packages missing from `packages.exs`;
   - `--graph` prints a mermaid graph.
4. Add `mix orbital.new_package NAME --deps a,b [--dev-only]`. It generates:
   - `packages/NAME/mix.exs`: elixir ~> 1.19; path deps; the tools dep; workspace tags; a
     `precommit` alias that calls the gate; `test.fast` (excluding exhaustive and integration);
   - `lib/<namespace>.ex` with a moduledoc;
   - `layers.exs` with one layer;
   - `.formatter.exs`, `test/test_helper.exs` and `README.md`;
   - its entry in `packages.exs`, kept sorted.
5. Add `mix orbital.rename --map FILE [--map FILE...] [--dry-run]`.
   - Map files evaluate to a list of `{"Old.Prefix", "New.Prefix"}` tuples. Longest prefix wins,
     and a prefix renames every module beneath it.
   - It rewrites `defmodule` lines, every alias form (including `alias X.{A, B}`), fully
     qualified references, `@behaviour`/`use`/`import`/`require`, and `__MODULE__`-relative
     docs, across `packages/**/{lib,test,priv,docs}`, `tools/` and `apps/`.
   - String literals equal to a renamed module name are listed for review, not rewritten.
   - It moves files to match the new namespace path (`lib/orbital/<pkg>/...`).
   - It prints counts.
   - Test it on a scratch copy of the repo.
6. Add `tools/gate PKG...`, implementing exactly the gate described in AGENT_GUIDE.md. It
   computes dependents from mix.exs path deps, supports `--no-dependents`, excludes the
   workbench, and stops at the first failure with a clear message.

**Done when** all the tasks work on the current tree and `tools/gate orbital_core` is green (it
also checks planning and dynamics). Document everything in a root README section.

## S3: Groundwork cleanup · S · deps: S1
1. Delete the empty untracked directories under `top/` (activity/, communications/, policy/,
   timeline/, study/, …). Verify each one is empty first.
2. Remove the non-existent `orbital_dynamics/release` path from
   `packages/orbital_dynamics/layers.exs`.
3. Fix BUG-PRE-1 in `top/campaign_planner/quality_gate_source_reports.ex:59`.
   - The call passes `(prior_plan, @summary_keys, ["prior_plan"])` to
     `Collection.embedded(container, prefix, keys, suffix)`.
   - Make it match how its sibling functions call `embedded/4`, and remove the
     "as it always has" comment.
   - Regenerate any affected fixtures, run the oracle diff, add an oracle_expected entry, and
     mark the bug fixed.

---

# Phase 1: kernel, astro, mission

## A1: Declared artifact identifiers · M · deps: S2, S3 · behaviour change: yes
**Goal:** artifact content and fingerprints never contain module names, so renames are
data-neutral (PLAN principle 7).
1. Inventory every `lib/` occurrence in all packages of:
   - `inspect(__MODULE__)`, `to_string(__MODULE__)`, `Atom.to_string(__MODULE__)`,
     `"#{__MODULE__}"`;
   - `inspect(mod)` or `Module.split` where `mod` is a module;
   - string literals beginning with `"OrbitalDynamics.` or `"Elixir.`.

   Classify each as: artifact/report content · hash/fingerprint input (e.g. CandidateRefresh
   ExecutionPolicy) · error or log message · other.
2. For content and hash inputs, introduce declared identifiers (lower_snake dotted strings such as
   `"campaign_planner.v1"`). Provide them as callbacks where a behaviour exists (e.g.
   `c:Propagator.id/0`) or as module attributes otherwise.
3. Update consumers that match on these strings: Contracts.Inference, and CadenceImport's
   comparisons with `"OrbitalDynamics.CampaignPlanner.V3"`.
4. Leave log and error messages alone.
5. Regenerate the affected fixtures. Run the oracle diff. Add an oracle_expected entry with the
   full old → new identifier table.

**Done when** a committed grep script finds no module-name strings flowing into artifacts or
hashes (residual intentional cases are listed in DECISIONS) and the gate is green.

## A2: Shared canonical encoding · M · deps: S2
1. Survey the private definitions of `encode_value`, `encode_key`, `stringify_keys`,
   `compact_map`, `numeric_or_nil`, `numeric_value`, `first_number`, `stable_id_or_nil`,
   `maybe_put`, canonical-JSON helpers and SHA-256 helpers in every package. Record the variants
   and which clauses each has (keyword lists, tuples, structs, atoms, DateTime) in DECISIONS.
2. Create `Artifact.Encoding` at `core/artifact/encoding.ex`.
   - Use superset semantics; document each choice.
   - Add unit tests in orbital_core.
3. Replace every private copy **in `packages/orbital_planning` only**. Other packages adopt it
   later in nodes that rewrite that code.
4. Run the oracle diff. Record each output change as a DECISION (intended, with an
   oracle_expected entry) or a BUG.

**Done when** grep shows no private copies of those helpers in orbital_planning and the gate is
green.

## B1: Nx backends package · S–M · deps: S2
1. Run `mix orbital.new_package orbital_propagators_nx --deps orbital_core`.
2. `git mv` `core/propagators/{two_body_nx,two_body_nx_compiled,two_body_exla_cpu,j2_exla_cpu}.ex`
   and their tests into it. `nx` is a hard dependency there and `exla` optional.
3. Add a `Propagator.Registry` in core. It resolves backend names to modules from the built-ins
   plus application-env registrations; orbital_propagators_nx registers its four backends.
4. Replace the hard-coded name maps with registry lookups:
   - `plan/study/manifest.ex` (around lines 45–57);
   - `core/model_validation/registry.ex`;
   - `core/propagators/backend_acceptance_policy.ex`;
   - `top/benchmark.ex`;
   - `top/validation.ex` and `top/validation/dependency_policy.ex`.
5. Remove nx/exla from `packages/orbital_core/mix.exs`. `orbital_dynamics` depends on
   orbital_propagators_nx (it is the distribution package).
6. Write `refactor/renames/orbital_propagators_nx.exs`.

**Done when** `mix deps.tree` in orbital_core shows no nx, the gate is green, and the moved Nx
tests pass.

## E1: Astro consolidation · L · deps: S2 · behaviour change: possible
Scope: astro and analysis modules in `core/`, plus their call sites anywhere.
1. Merge `Target` and `GroundStation` into one `SurfaceSite` (latitude, longitude, altitude,
   minimum elevation, optional priority). Manifest JSON keys stay as they are.
2. Merge the environment abstractions into one provider behaviour.
   - `Environment.Provider` and `SphericalScene.Environment` become one; `SphericalScene`
     consumes it.
   - Delete `SphericalScene.FixedEnvironment`'s duplication of FixedSunProvider and
     ConstantEarthRotationProvider.
   - Give `CampaignEnvironmentProvider` and `SphericalScene.CampaignEnvironment` neutral names
     (e.g. `CachedEnvironment`), keeping a renames-map entry.
   - Expose the epoch-cache capability as part of the behaviour (B2 depends on this).
3. Express `AccessGeometry` through SphericalScene geometry with a constant-rotation provider, or
   record in DECISIONS why not.
4. Replace the ~35 private `finite_number?` definitions in core with an `Arguments` helper.

**Done when** the gate is green, the core tests for these areas pass, and the oracle diff is
empty or declared.

## B2: Mission-analysis engine de-hardcoding · L · deps: E1
Scope: `core/mission_analysis/**`, `core/mission_analysis.ex` and their tests.
1. Replace each module-identity fast path with an optional behaviour callback:

   | location | today | becomes |
   |---|---|---|
   | `mission_analysis.ex:77` | `Function.info(...)` compared with `ReferenceResolution` | a sampler/resolution callback |
   | `mission_analysis.ex:96` | `RefinedScreen.within_budget?` | an optional screening callback |
   | `mission_analysis.ex:148, 714, 786` | `CampaignEnvironment.with_epoch_cache` | the E1 environment-cache capability |
   | `mission_analysis.ex:794–795` | hard-coded `Models.Imaging` / `Models.Illumination` | an optional `Model.shared_search_key/1` |
   | `path/runner.ex:449` | `Checks.ReflectedBeam` special case | an optional `Path.Check` interval-index callback |
   | `opportunity/runner`, `resource/idle_battery` | `RefinedScreen` calls | the screening callback |

2. Promote `Scheduling.Work` → `MissionAnalysis.Budget` and `Models.SurfaceSupport` →
   `MissionAnalysis.Support`, and update their roughly 15 users.
3. Break the namespace cycles attitude↔path, attitude↔resource and attitude↔scheduling by
   extracting the motion/horizon primitives (e.g. into `MissionAnalysis.Motion`).
4. Give `mission_analysis` sub-layers in `packages/orbital_core/layers.exs`, so the layer check
   enforces this bottom-to-top order:
   1. support / budget / motion
   2. models / path / resource
   3. attitude
   4. scheduling
   5. runner
   6. reference adapters
   7. plan_revision / operations
   8. studies / benchmarks / quality cases

   Keep `plan_validation` in its own layer that depends on no engine module except an input
   constant (see B3b).
5. The engine (layers 1–5) must not reference Illumination, ReflectedBeam, BeamIntervals,
   RefinedScreen, J2Sampler, ReferenceResolution, `*.Reference`, PlanRevision, Operations or any
   study, benchmark or quality case.

**Done when** the gate is green, the MA tests in orbital_core pass, and the oracle diff is empty.

## B3a: Move mission analysis out of orbital_core · M · deps: B2, B1
1. Run `mix orbital.new_package orbital_mission_analysis --deps orbital_core`.
2. `git mv` everything mission-analysis into it:
   - `core/mission_analysis/**` and `core/mission_analysis.ex`;
   - the `mix orbital_dynamics.mission.*` tasks;
   - the MA tests;
   - the MA parts of `packages/orbital_core/priv/validation`;
   - `packages/orbital_core/studies` → `priv/studies`;
   - `packages/orbital_core/docs/mission_planning`.
3. Replace relative `"studies/..."` reads with `Application.app_dir/2` paths.
4. `top/validation/event_search/finite_sun_check.ex` uses MA, so orbital_dynamics gets a dep on
   the new package (temporary; C7 moves that file).
5. Update the workbench's mix.exs (best effort; log breakage under the `workbench` tag).

**Done when** orbital_core contains no MissionAnalysis, the gate is green, and the MA tests pass
in their new home.

## B3b: Split the mission-analysis family · L · deps: B3a
Create these packages and move modules according to PLAN.md:

| package | contents | deps |
|---|---|---|
| `orbital_reflector` | Models.Illumination, Path.Checks.ReflectedBeam, Path.BeamIntervals, and the illumination / reflect_like studies in its priv | mission_analysis |
| `orbital_mission_reference` | ReferenceMission, ReferenceResolution, RefinedScreen, J2Sampler, OrbitDesign, the `*.Reference` modules, PlanRevision, Operations, the mission mix tasks, and the remaining studies in priv | mission_analysis (+ reflector, for the demo studies) |
| `orbital_mission_verification` | PlanValidation, attitude_path_check, baseline_check, wheel_check, verification_baseline, priv/validation | **orbital_core only**, never the engine |
| `orbital_bench` (`--dev-only`) | constellation_{assessment,benchmark,scaling}, maintenance_work_benchmark, service_workload, `*_quality_cases` | as needed |

- Models must resolve by name through a registry or the reference app's config. The engine
  never names reflector modules.
- PlanValidation's use of `Scheduling.CommandDelivery.max_*` becomes an input or a constant
  owned by verification (DECISIONS).
- Decide whether resolution_study and trade_study stay in the engine (the default, since they
  are mission-independent) and record the choice in DECISIONS.

Write the renames maps. **Done when** the gate is green, the moved tests pass in their packages,
and `mix orbital.packages` is green.

## C1: orbital_artifact package · M · deps: A1, A2
1. Run `mix orbital.new_package orbital_artifact`; it has no deps.
2. `git mv` `core/artifact.ex` and `core/artifact/**` (including A2's Encoding) into it.
   orbital_core depends on it, and every package that uses `Artifact.*` declares it directly.
3. From `top/`, move the generic engine modules if xref shows they have no domain dependencies:
   `Schema.JsonDocument`, `Schema.JsonExport`, `Schema.FileLint`, `Schema.Report`,
   `Schema.CommonJsonSchema`, `Contracts.Registry`, `Contracts.RegistryCapability`, and the
   generic part of `Contracts.Inference`. Split any that mix generic and domain code; anything
   left behind goes into DECISIONS for C2/C3.
4. Remove the `accepted_planning_state.v1` special case from `Artifact.ExportPolicy` by making it
   data supplied by that contract.

**Done when** the gate is green and orbital_artifact has zero deps.

## C2: Spec format and derivation ◆ · L · deps: C1 · design node
**Goal:** declare each artifact once and derive both its validator and its JSON Schema.
1. Trace three pilots end to end:
   - `accepted_planning_state.v1`: `OrbitData.AcceptedStateContract`, `AcceptedStateContractChecks`,
     and in the top package `Schema.AcceptedStateJsonSchema`, ExecutionStateSchemaProviders,
     ReferencePolicyPropertyRouter and PlanningReferencePropertyDispatch.
   - `contact_allocation_report.v1`: `Contracts.ContactAllocationReportRegistryContracts`,
     `ContactAllocationValidation`, `ContactAllocationReportContracts`,
     `ContactAllocationCapabilityContext`, `ContactAllocationReportJsonSchema`,
     `Schema.GroundNetworkPropertyRouter`, `StandaloneCommunicationsPropertyDispatch`,
     `GroundNetworkSchemaProviders`, `Schema.FieldTypeHints`.
   - `campaign_plan.v1`: `CampaignRegistryContracts`, `CampaignArtifactValidation`,
     `CampaignPlanContracts`, `CampaignPlanSearchContracts`, `CampaignPlanJsonSchema`,
     `CampaignArtifactPropertyRouter`/`Dispatch`.
2. Design `Artifact.Spec`.
   - Declaration: `use Artifact.Spec, name:, family:, version:` and
     `field :name, type, opts`.
   - Types: string, stable_id, integer, number (finite), boolean, `enum(values)`, map,
     `list_of(t)`, `map_of(t)`, `nested(SpecModule)`, json_term.
   - Options: required, nullable, min, max, pattern, const, description.
   - Also declared: `model_limits`, `assumptions`, and vocabularies **referenced from the
     producer** (one source of truth).
   - An optional `semantic_checks/2` callback for cross-field and replay invariants.
   - Generated: `validate/2` (same error format as today's Contract errors), `json_schema/0`
     (matching today's export conventions), and the `Artifact.Contract` behaviour, so the
     current registry keeps working.
3. Implement the three pilots as specs beside their producers. The registry lists the spec
   module; the old modules are deleted, or delegate if still shared.
4. Build an equivalence harness, `Artifact.Spec.Equivalence`, and commit it with tests. C5 reuses
   it. It must show:
   - the derived JSON Schema equals `schemas/<name>.schema.json` modulo key order, or each
     difference is recorded in DECISIONS and the schema file regenerated;
   - the old and new validators give identical accept/reject results and error paths on
     (a) the checked-in study_results and (b) a generated mutation corpus: every required field
     dropped, a wrong type per field, an out-of-enum value per enum field.
5. Write `refactor/SPEC_GUIDE.md`: a step-by-step recipe for converting one artifact, with
   examples and pitfalls. The C5 agents follow it.

**STOP:** the orchestrator reviews the design before C3 and C5 start.

## C3: Per-package catalogues · M · deps: C2
1. Add an `Artifact.Catalog` behaviour with `specs/0`.
   - Give each existing package one catalogue module.
   - `Contracts.RegistryCatalog` becomes the aggregate: the package catalogues plus its own
     still-central list, which shrinks during C5.
2. Add `Artifact.Catalog.validate/2` and `infer/2`. Give each package a test helper,
   `assert_valid_artifact/1`, that uses its own catalogue plus lower ones, so tests no longer
   need the central `Schema`.
3. Move the three pilots' contract tests into their producer packages using the helper. This
   proves the path that frees the stuck tests.

**Done when** the gate is green and the pilot tests pass in their packages.

## E3: Dissolve orbital_core into foundation / astro / events · L · deps: B3b, C1, E1, B1
1. Create these packages:
   - `orbital_foundation` (`--deps orbital_artifact`);
   - `orbital_astro` (`--deps orbital_foundation`);
   - `orbital_events` (`--deps orbital_astro`).
2. Move modules as listed in PLAN.md.
   - `Units` and (temporarily) `ContactDirection` go to foundation.
   - The application supervisor goes to astro. The `events.demo` task goes to events.
3. orbital_core remains only as a residual holding OrbitData, Search, Optimizer, ModelValidation
   and RuntimeTelemetry; E4 empties it.
4. Update every dependent's mix.exs, split the core tests across their new packages, write the
   per-package `layers.exs`, and write the renames maps. The workbench is best effort.

**Done when** the gate is green across the workspace and every moved core test passes in its new
home.

## E4a: orbit_data package · S · deps: E3
Create `orbital_orbit_data` (`--deps orbital_astro`) and move `OrbitData.*` and its tests,
including any top-package orbit-data tests that don't use the central Schema.

## E4b: optimization package · S · deps: E3
Create `orbital_optimization` (`--deps orbital_astro`) and move `Search` and `Optimizer.*`.
Move the optimizer and search tests from the top package that don't need the central Schema.

## E4c: assurance package · M · deps: E4a, E4b, C1
1. Create `orbital_assurance` (`--deps orbital_artifact`).
2. Move ModelValidation (from residual core), plus `Validation.ModelAcceptanceReport`,
   `SafetyCaseSummary` and `DependencyPolicy` from the top package.
3. Add a registration behaviour so each package contributes its own model-validation entries.
   For example, orbital_propagators_nx registers its own backends.
4. `RuntimeTelemetry` moves to orbital_bench.
5. **Delete the now-empty orbital_core package** and every reference to it.

## E5: studies package · M · deps: E4c
1. Create `orbital_studies` (`--deps orbital_events,orbital_orbit_data,orbital_planning`). The
   planning dep is temporary; F7 narrows it.
2. Move Study, Study.Manifest, StudyRunner, StudyRun, StudyCheckpoint, ResultSet and MissionPlan
   from planning, and StudyResultArtifact from the top package.
3. Add a manifest section-extension behaviour. The `candidate_refresh` manifest sections
   (about 296 lines) move to the top package's campaign side and register through it.
4. Move the study mix tasks (manifest.lint, study.report) from planning.

**Done when** orbital_planning has no study pipeline and no dependency on astro or events, and
the gate is green.

## R1: Rename barrier 1 ■ · M · deps: E5, C3, A1, B3b
1. Apply the renames maps with `mix orbital.rename` for: artifact, foundation, astro, events,
   propagators_nx, orbit_data, optimization, assurance, mission_analysis, reflector,
   mission_reference, mission_verification, bench and studies.
2. Any module in those packages without a mapping gets one derived from the PLAN rule; record it
   in its map file.
3. Rename the mix tasks in those packages to `orbital.<area>.<task>` and record the old → new
   names in DECISIONS.
4. Update the oracle entry points. Any fixture that changes is a bug in A1: log it.

**Done when** the gate is green everywhere and no old names remain for renamed modules (grep).

## M1: Milestone 1 · deps: R1
1. Run the full suite in every package and record wall times.
2. Compare with BASELINE.md: classify each failure as pre-existing or new. Attribute new ones to
   nodes cheaply (log and blame, at most ~10 minutes each) and log them in BUGS.md.
3. Run the oracle diff against the S1 baseline and reconcile it with `oracle_expected.md`.
4. Write `refactor/milestones/M1.md`.
5. Change no code, except fixing test infrastructure broken by moves (fixture paths, support
   paths).

---

# Phase 2: contracts and lineage

## C4: Untangle shared contract helpers · L · deps: R1
**Goal:** no contract for a core- or planning-owned artifact reaches campaign code, even
transitively.
1. Commit a script that computes each contract module's transitive xref closure and maps its
   artifact to a subject package (seed: `refactor/analysis/contract_owner_packages.txt`).
2. Split the helpers that drag campaign in into a generic half (field shape, changed-fields,
   branch-event primitives) and a campaign half:
   - `candidate_diff_contracts.ex`
   - `quality_gate_handoff_contracts.ex`
   - `campaign_repair_quality_gate_handoff_contracts.ex`
   - `HandoffFieldContracts`
   - `DecisionSupportValidation`
   - `OperatorReviewValidation`
   - `OptimizerObjectiveContracts`
   - `ActivityContextContracts`
   - `BranchEventContracts`
   - the `PolicyValidation` → `AuthorityContextContracts` → `CampaignArtifactValidation` /
     `BranchComparisonReportContracts` chain
   - the `TimelineArtifactValidation` → `OperatorReviewValidation` chain
3. An `operator_review_package` embedded in a planning artifact becomes a nested contract
   reference resolved through the catalogue, not a direct call.
4. Vocabulary that non-campaign contracts read from campaign `capabilities()` moves to its
   rightful producer.

**Done when** the script proves the goal (exceptions are listed in DECISIONS) and the gate is
green.

## C5a–C5g: Spec migration batches · L each (C5c, C5f: XL) · deps: C4
**Common brief.** Follow `refactor/SPEC_GUIDE.md`. For each artifact in your batch:
1. **Before deleting anything**, capture the old behaviour with the equivalence harness.
2. Write the Spec beside the producer, in the producer's package and namespace directory.
3. Move the real semantic cross-checks out of the old `*_contracts.ex` into `semantic_checks` or a
   sibling `<Producer>.Spec.Checks` module.
4. Register the spec in that package's Catalog.
5. Delete the artifact's old registry contract, `*_validation` wiring, capability context,
   JSON-schema module, and schema router/dispatch/provider clauses.
   - Shared pieces still used by artifacts outside your batch stay; list them for C6.
   - In `schema.ex`, the routers and RegistryCatalog, only delete your own lines.
6. Prove equivalence, or declare each difference in DECISIONS and oracle_expected.
7. Regenerate `schemas/<name>.schema.json` from the derived schema.
8. Move the artifact's contract tests into the producer package, using the package helper.

**Batch membership** is by artifact-name prefix (`refactor/analysis/contract_names.txt`). An
artifact that matches no batch is left for C6.

| node | artifacts |
|---|---|
| **C5a** | Core/astro/mission/studies-owned: optimizer and local-search certificates, backend_acceptance_policy, model_acceptance / safety_case / dependency / validation reports (assurance), environment capability, study_result, study_manifest (schema-only today), study_checkpoint (none today: add one), lint reports. accepted_planning_state is already done. |
| **C5b** | `timeline*`, `policy*`, `approval*`, authority_context, `activity*`, activity_template, `maneuver_review*` / maneuver_recommendation |
| **C5c** | `contact*`, `station*`, `command_window*`, `link*`, `relay*`, `provider_counteroffer*`, `proposed_contact*`. contact_allocation_report is already done. |
| **C5d** | `resource*`, `subsystem*`, `model_capability*` |
| **C5e** | `candidate_refresh*`, `candidate_diff*`, `freshness*`, `refresh_budget*`, refresh feedback rows |
| **C5f** | `campaign_*` (including `campaign_strategy_produced_surface_contracts.ex`, 3.9K lines), `branch_*`, `strategy_*`, `objective*`, `optimization*`, `plan_change*`, campaign-side `quality_gate*` |
| **C5g** | `operator_review*`, `cadence_import*`, `operational_readiness*`, `operational_quality_gate*`, `timeline_feedback*`, `execution_*`, `command_*` / approval handoffs |

**Done (each)** when every batch artifact is spec-derived, its tests live in the producer
package, equivalence is proven or declared, and the gate is green.

## C6: Remove the legacy schema machinery · L · deps: C5a–C5g
1. Migrate any leftover artifacts first.
2. `schema.ex` becomes a thin delegate to the aggregate catalogue: derived JSON-schema export,
   lint, `validate_artifact`.
3. Delete:
   - every `*_schema_providers`, `*_property_dispatch` and `*_property_router`;
   - `lazy_provider_resolver` and `FieldTypeHints`;
   - every `*CapabilityContext`;
   - the remaining `*_registry_contracts` and `*_validation` wiring;
   - the old `RegistryCatalog` list.
4. Delete the `ContractRegistry` port. Campaign code validates through its own catalogue plus the
   lower ones.

**Done when** `top/contracts` and `top/schema` hold only aggregation, export, lint and inference
(under ~3K lines), `schemas/` are fully derived, and the gate is green.

## C6u: Remove spec bridges · L · deps: C6 (added by the orchestrator after C5d)
Many C5 specs are **bridged**: their `semantic_checks/2` delegate to the old hand-written validators, which
were moved beside the producers.
1. For every bridged spec, inline the genuine cross-field and replay checks into `semantic_checks/2` (or a
   sibling `Spec.Checks` module).
2. Delete the old validator modules and the shared helpers nothing else uses.
3. Prove equivalence with the recorded snapshots.
4. Run each package's catalogue tests.
5. List the number of bridges before and after; the target is zero.

The orchestrator may split this node per package (planning / campaign).

## C6u2: Remove the remaining spec bridges · L · deps: C6u, F2c (added by the orchestrator)
See `refactor/nodes/C6u.md`. 12 specs remain bridged:
- the `CampaignArtifactValidation` hub chain: campaign_plan, campaign_repair, campaign_strategy, strategy_recommendation, operator_review_package, cadence_import_manifest;
- the `ResourceValidation` hub: the 4 resource_projection/resource_filter specs and contact_filter_report;
- source_window_lineage.

Do:
1. Convert the hub callbacks to `contract(...)` fields using `semantic_checks: :after_own_primitives`.
2. Prune the primitive checks that the specs derive, from the ~40 relocated `*.Checks` modules.
3. Equivalence must hold against the recorded snapshots.

## C7: Evidence package and fixture replacement · L · deps: C6
1. Create `orbital_evidence` (`--dev-only`) and move into it:
   - `Validation.ExternalTruth/**` and the event-search checks (including `finite_sun_check`);
   - the EventTiming Orekit contracts (`orekit_access_contract_authority`,
     `propagator_coupled_access_error_contract`);
   - `TestSuite` and the `events.verify` task.
2. Replace `Validation.ArtifactObservations` (126 modules) with a generic path-based extractor.
   Its paths are declared per contract or derived from the spec.
3. Replace `Validation.ReferenceFixtures` (49 modules) with expected values stored as priv JSON.
4. Update the ~99 tests that use them. Packages that need them add the dep with
   `only: :test`.
5. `SchemaMigrationReport` stays in the top package. Delete what is left of `top/validation`.

**Done when** the gate is green and the touched tests pass.

## D1: Lineage engine and pilot ◆ · L · deps: R1 · design node
1. Create `orbital_lineage` (`--deps orbital_artifact`).
2. Design one engine from `CandidateRefresh.SourceReports.Collection` and
   `CampaignPlanner.SourceReports.Collection`.
   - Unify the tuple order and the trust-boundary placement.
   - Traverse embedded `result_artifact.v1` with trust-boundary inheritance.
   - Include the 13 aggregation ops of `CandidateRefresh.SourceReportProjection`, projection to
     prefixed fields, and risk-context value collection.
3. Families are declared as data in **one declaration table per stage** (collect, summary,
   provenance, risk, branches, risk_context, review_rows, handoff_rows). Stage migrations are
   then file-disjoint.
4. Pilot: migrate the `link_capacity` and `contact_allocation` families through all 8 stages and
   delete their old per-family modules.
   - CR source_reports → CR source_report_summary → CR replay_summary → CP `*_replay_risk` →
     CP `*_source_reports` / pressure branches → RRC → OR rows → CI rows.
   - The oracle diff must be empty or declared.
5. Write `refactor/LINEAGE_GUIDE.md` for the D2 agents.

**STOP:** the orchestrator reviews the design before D2 and D3 start.

## D2a–D2f: Stage migrations · L each · deps as in the graph
Follow `refactor/LINEAGE_GUIDE.md`. Each node migrates **every family** for its stage, deletes the
old per-family modules, and runs the oracle diff (empty or declared).

| node | stage | today |
|---|---|---|
| **D2a** | collection | CR `source_reports/` (35 files), CP `*_source_reports` (8.1K). Delete both old Collection modules. |
| **D2b** | summary | CR `source_report_summary/` (193 files, 19.8K) |
| **D2c** | provenance | CR `replay_summary/` (111 files): rename the code concept to **provenance projection**. Artifact field names stay unless the change is declared. Fix the back-edge in `replay_summary/timeline_preservation/replay_input.ex`, which calls `OperatorReview.from_*`: consume review packages as data. |
| **D2d** | risk | CP `*_replay_risk` (2.8K), `event_risk_indicator` (1.9K), `strategy_pressure_risk` (1.1K, becomes a lookup table), `pressure_risk_fields`, RecommendationRiskContext (4.3K) |
| **D2e** | feedback | One operational-feedback normalization across CP `*feedback*` / `realized_*` (10.1K) and CR `operational_feedback/` (5.9K). Their availability token lists are identical. |
| **D2f** | review / handoff rows | OR `PackageBuilder` counts become `Enum.frequencies`-style declarations. The OR and CI passthrough row builders (~5.7K passthrough lines) become declared row specs. The 8 CR source_reports files that parse OR/CI rows (`review_rows/5`) use declared row schemas. |

## D2e2: Feedback provenance follow-up · M · deps: D2e (added by the orchestrator)
D2e unified feedback normalization and validation. Still duplicated between the planner's
`*feedback*` / `realized_*` modules and candidate_refresh's `OperationalFeedback`: trust-boundary
handling, provenance, sources and aggregation. Unify them in `campaign_evidence/feedback/`, the same way
D2e did. Oracle identical.

## D3a: Pressure branches and events · L · deps: D2d
For CP `*_pressure_branches` (37 files, 10.9K) and `*_pressure_events` (3.4K): keep the genuine
threshold and branch logic, and turn the field shuffling into declarations. The oracle diff must
be empty or declared.

## D3b: timeline_diff consolidation · M · deps: D1
Consolidate CP's `timeline_diff_*` micro-modules (65 files, 6.7K) into a few cohesive modules,
and delete pure-delegation facades such as `TimelineDiffObservationLightingFields`.

## D3c1 / D3c2 / D3c3: Residue removal · L each · deps: D2f, D3a (+ D3b for D3c1)
**All three nodes:**
- Remove callback-injection threading (`Keyword.fetch!(callbacks, …)`, `callback!`,
  `default_callbacks`; 1,615 lookups in total).
- Adopt `Artifact.Encoding` and delete the remaining private helper copies.
- No `String.to_atom` on data.

| node | scope | specifics |
|---|---|---|
| **D3c1** | `top/campaign_planner/**` | Delete `CampaignPlanner.ValueEncoding`, including `get_key/2`'s `String.to_atom`. |
| **D3c2** | `top/candidate_refresh/**` | Split `accepted_state_evidence_authority.ex` (7.4K lines, 632 private functions): generic bounded traversal and redaction go to `Orbital.Artifact.JsonSafety`; covariance and OrbitData rules go to `orbital_orbit_data`. Split `execution_policy.ex` (1.8K). |
| **D3c3** | `top/operator_review/**`, `top/cadence_import/**`, `top/operational_readiness/**` | Split `manifest_router` (1.6K) and `consumer_conformance` (1.4K). |

## D4: Campaign back-edges · M · deps: D3c1, D3c2, D3c3
1. Move the `OperationalReadiness` internals that CR and CP use (`AvailabilityReasons`,
   `SummaryLineage`) into the evidence-bound module group.
2. Commit `refactor/scripts/D4/campaign_split_check`. Given a module → target map, it proves the
   split campaign ← campaign_evidence ← replanning ← review is acyclic. Seed the map from
   `refactor/analysis/campaign_file_classification.txt`.
3. Fix or list every remaining back-edge. G1 uses the checker.

## M2: Milestone 2 · deps: C7, D4
Same procedure as M1. Report in `refactor/milestones/M2.md`.

---

# Phase 3: ops planning

## F1: Activity lifecycle and normalization · L · deps: C6
1. Merge `Activity.LifecycleTransition` (atoms, struct) and the Timeline lifecycle (strings,
   maps: `LifecycleEventPolicy` and its relatives) into one `Activity.Lifecycle` that works on
   both forms. Declare each vocabulary once.
2. Move the 29 `Timeline.Activity*` context and policy modules (~2.6K) and
   `Timeline.normalize_activity(ies)` into `Activity.Normalize`.
3. Place the comms-facet contexts (StationCalendarContext, ThroughputContext, ProviderResult,
   CommandWindowContext, ~1.0K) under activity facets or contacts (DECISIONS).
4. Move `ContactDirection` under the activity area.
5. ContactIntent and CommandWindow call `Activity.Normalize`, which removes communications'
   dependency on Timeline.

## F2a: Activity facets, introduction ■ · L · deps: F1
1. Split the 226-field `Activity` struct into a core (identity, interval,
   status/approval/lock, dependencies, provenance) plus facet structs: contact/station,
   link/data, resource, observation feedback, thermal/pointing.
2. Collapse synonym fields to one canonical name each (e.g. `planned_volume_mb` /
   `planned_data_volume_mb`) and record the table in DECISIONS.
3. Replace `common_fields!` / `common_opts_from_map!` (~2.2K lines of field-by-field validation)
   with spec-derived facet validation.
4. Provide a **temporary compatibility layer** (`Activity.get/2` plus the flat map codec), so
   consumers keep compiling until F2b migrates them.
5. JSON encoding becomes nested facets. Bump every artifact that embeds activities and record it
   in oracle_expected.

## F2b1 / F2b2 / F2b3: Migrate facet consumers · M–L each · deps: F2a (F2b3 also D4)
Migrate callers off the compatibility layer. F2b1 also regenerates the specs and fixtures it
affects.

| node | scope |
|---|---|
| **F2b1** | `plan/communications`, `plan/resource_*`, `plan/timeline`, `plan/policy` |
| **F2b2** | orbital_studies (manifest activity input, MissionPlan) |
| **F2b3** | the top package (campaign, refresh, review, cadence) |

## F2c: Drop the activity compatibility layer ■ · S · deps: F2b1, F2b2, F2b3
Delete `Activity.get/2` and the flat codec. Gate the whole workspace.

## F3: Timeline decomposition · L · deps: F2c
1. Dissolve the callback threading: `timeline.ex` makes 174 `&fun/n` captures, and 53 of its 95
   submodules take callbacks.
2. Restructure into `Timeline.Report`, `Integrity`, `Diff` (including dependency impact),
   `Transition` (application plus revision replay), `Preservation`/`Protection` and
   `Publication`. Merge the 5–15 line micro-policies.
3. Move candidate rejection (~0.4K plus its slice of timeline.ex) to the top package's
   campaign area.
4. Move `TimelineFeedback` reconciliation (6.4K) down from `top/` into planning's timeline area.

## F4: Governance cleanup · M · deps: F2c
1. Policy's rule bundles (ground_network_allocation_v1, maneuver_authority_v1, …, ~1.1K lines)
   become data in priv.
2. The 7 near-identical ApprovalPolicy wrappers become one adapter with per-domain declarations.
3. Remove Policy's dependency on Timeline: the import-status vocabulary is declared in
   governance. Neutral naming happens in F8.

## F5: Contacts cleanup · L · deps: F4
1. Merge the 4 `ContactNormalization` modules and the 3 `ContactIdentity` modules.
2. Deduplicate the repeated helpers: `provider_result_values` (×7),
   `source_station_calendar_availability_candidates` (×7), `normalize_station_id` (×6),
   `normalize_activity_type_alias` (×6).
3. Remove the lower-layer `capabilities.handoff_artifacts` entries that name top-layer artifacts
   (`cadence_import_manifest.v1`, `operator_review_package.v1`). Declare handoffs on the
   consumer side.
4. Record the target structure in `refactor/renames/orbital_contacts.exs` without applying it:
   - `Communications.StationCalendar`, `ContactFilter` → `Orbital.Contacts.GroundNetwork.*`;
   - Contention, Allocation, Intent, CommandWindow, LinkCapacity, RelayDataPath →
     `Orbital.Contacts.ContactPlanning.*`.

## F6: Resources cleanup · M · deps: F4
1. Invert `ResourceSummary` → `ResourceProjection` (`flow_report`, `capabilities`).
2. Merge `ResourceProjection.ResourceSummaryInput` (653 lines) into ResourceSummary's normalizer.
3. Leave `DownlinkLinkBudget` with no dependencies beyond foundation and artifact.

## F7: Carve the ops packages · L · deps: F3, F5, F6
1. Create orbital_governance, orbital_activity, orbital_timeline, orbital_link, orbital_resources
   and orbital_contacts, with deps per PLAN.md.
2. Move modules and tests. Delete `packages/orbital_planning`.
3. Narrow orbital_studies' deps to activity and resources (plus events and orbit_data).
4. Update the top package's deps and write the renames maps.

## F8: Neutral scheduler-handoff vocabulary ■ · L · deps: F7, D4
1. Choose the neutral vocabulary (e.g. `scheduler_handoff` / `external_schedule_import`) and
   record it in DECISIONS. `provider: "cadence"` becomes data.
2. Replace the Cadence vocabulary across:
   - activity (the `cadence_import` field) and timeline (`cadence_import_status/type/id/provider/adapter`
     rows; the actions `prepare_cadence_import` and `review_invalid_cadence_import`;
     `CadenceImportPolicy`);
   - governance (match keys, and the built-in rule `missing_cadence_import_review`);
   - contacts (ContactIntent's `cadence_activity_type`) and resources;
   - campaign and evidence (the Cadence pressure-branch family becomes a generic handoff family);
   - review (`PackageBuilder` normalization; `CadenceImportGate` → `HandoffGate`).
3. `CadenceImport` becomes a generic `HandoffManifest`.
4. Cadence-specific mapping, rows and consumer conformance go to an `OrbitalDynamics.Cadence`
   namespace **inside the top package** (G3 carves it out), with a renames entry →
   `Orbital.Cadence`.
5. Bump the affected artifacts to v2, regenerate the specs, schemas and fixtures, and add the
   oracle_expected entries.

## R2: Rename barrier 2 ■ · M · deps: F8
Apply the renames maps for lineage, governance, activity, timeline, link, resources and contacts.
Update the oracle entry points. Same "done" criteria as R1.

## M3: Milestone 3 · deps: R2
Same procedure as M1. Report in `refactor/milestones/M3.md`.

---

# Phase 4: campaign and top

## G1: Campaign split design ◆ · M · deps: R2

> Orchestrator note after D4: the D4 split check (`refactor/analysis/campaign_back_edges.txt`) found 612
> upward edges under the planned order campaign ← campaign_evidence ← replanning ← review ← cadence.
> 382 of them run campaign → evidence: the V1 builders call the evidence family registries, and the
> family code depends only on lineage and artifact data. G1 must evaluate **inverting the order** so that
> `orbital_campaign_evidence` sits *below* `orbital_campaign`, depending only on lineage, timeline and
> contacts. Update PLAN.md and packages.exs accordingly if that holds.
1. Assign every module in `top/` to a target package: campaign, campaign_evidence, replanning,
   review, cadence or dynamics. Seed: `refactor/analysis/campaign_file_classification.txt`.
   This covers co-located specs too.
2. Run D4's `campaign_split_check` until it shows the split is acyclic. List each untangling still
   required, with file:line.
3. Write `refactor/analysis/campaign_move_map.exs`.

**STOP:** the orchestrator reviews the design.

## G2: Carve campaign_evidence · L · deps: G1 (re-planned by the orchestrator after G1, DEC-ORCH-2)
Follow `refactor/analysis/G1_split_report.md` and `refactor/analysis/campaign_move_map.exs`.
Order is evidence <- review <- campaign <- replanning; cadence on review; dynamics on top.
1. Create `orbital_campaign_evidence` (deps per report section 7) and move into it every module the
   move map assigns to it, including the 83 "moved down" helpers and the evidence contracts.
2. Untangling U2: the evidence-side callers of `CandidateRefresh` facade delegates call the delegates.
3. Untangling U3: define behaviour `Orbital.CampaignEvidence.ReviewServices` and an app-env
   registration key (like `:artifact_catalogs`); evidence calls review services through it. Until
   orbital_review exists, the top package registers the implementation.
4. Move the tests the map assigns to the package; write `refactor/renames/orbital_campaign_evidence.exs`
   (do not apply it), update packages.exs, layers.exs.
Re-run `refactor/scripts/G1/split_model.py --write` first: C6u2 may have changed contract files.

## G3: Carve review and cadence · M · deps: G2
1. Create orbital_review (OperatorReview, OperationalReadiness, ManeuverReview, HandoffManifest,
   HandoffGate, TimelineFeedbackReport, the review contracts and the 53 family row specs) and
   orbital_cadence (from `OrbitalDynamics.Cadence`). orbital_review implements and registers
   `ReviewServices` (U3).
2. Move the tests and write the renames maps.

## G3b: Carve campaign and replanning · L · deps: G3
1. Untangling U1: split the `CampaignPlanner` facade; V2/V3 entry points (repair, strategy) move to
   `Orbital.Replanning`; the facade keeps V1; `strategy_orchestration.ex` stops calling
   `CampaignPlanner.repair/1`.
2. Create orbital_campaign and orbital_replanning per the move map (contracts follow the map,
   including the 28 that sit above their artifact's owner: leave a follow-up list), ManifestSection.
3. Move the tests and write the renames maps.

## G4a: Thin the top package · L · deps: G3b
1. `orbital_dynamics.ex` (280 public functions) becomes a thin `OrbitalDynamics`:
   `validate_artifact`, `capability_catalog`, `run_study`, schema export, and the catalogue
   aggregation.
2. Mix tasks move to their owning packages; the schema tasks stay.
3. `Benchmark` and `OperationalScale` move to orbital_bench.
4. Whatever remains in `top/` is distributed.
5. Delete facade functions; G4b retargets their test callers.

## G4b1 / G4b2 / G4b3: Retarget tests · M–L each · deps: G4a
Tests in `packages/orbital_dynamics/test` that exercise one package move to it and call that
package's API instead of the facade.

| node | tests for |
|---|---|
| **G4b1** | artifact, astro, events, orbit_data, optimization, studies, assurance, mission packages |
| **G4b2** | governance, activity, timeline, link, resources, contacts |
| **G4b3** | campaign, evidence, replanning, review, cadence |

Each runs its moved tests.

## G4b4: Finish test retargeting · M · deps: G4b3, C6u2 (added by the orchestrator)
Move the campaign aggregator specs out of `CentralCatalog` into their packages, re-move the 262
tests G4b3 moved back, retarget the remaining FacadeCompat callers and delete the shim (BUG-G4a-1).

## G5: Workbench repair (optional) · M · deps: G4a
Point `apps/orbital_workbench` at the new packages and get it compiling and booting. Resolve its
`workbench`-tagged bugs.

## R3: Rename barrier 3 ■ · M · deps: G4b1, G4b2, G4b3, G4b4
1. Apply the renames maps for campaign, campaign_evidence, replanning, review, cadence and
   evidence, and tidy the remaining `OrbitalDynamics.*` modules in the top package.
2. **Done when** `grep -r "OrbitalDynamics\." packages/*/lib` hits only `packages/orbital_dynamics`.

## M4: Final milestone · deps: R3
1. Run the full suites everywhere.
2. Diff the oracle against the S1 baseline and reconcile **every** difference with
   `oracle_expected.md` or BUGS.md.
3. `mix orbital.packages --strict` must pass, meaning no legacy or transitional edges remain.
4. Write a README per package (purpose, public API, dependencies). Add the package map
   (`mix orbital.packages --graph`) to the root README.
5. Write `refactor/milestones/M4.md`. The orchestrator then runs the final BF batch and prepares
   the fast-forward of `main`.

The orchestrator split M4 into two parallel nodes. **M4a** covers steps 1, 2 and 5: full suites, oracle reconciliation and
`M4.md`, with no code changes. **M4b** covers steps 3 and 4: the strict package check (drop the legacy and transitional
entries) and the READMEs.


---

# Phase 5: post-M4 follow-ups (added by the orchestrator, 2026-12-06)

These are the follow-ups DEC-ORCH-2, DEC-ORCH-3 and the M4 report deferred (`refactor/milestones/M4.md`,
"Follow-ups after the merge"). P5a, P5b, P5c and P5d run in parallel; P5e runs alone.

## P5a: G4c, test fixture relocation · L · deps: M4
1. Move the shared `study_results` / `studies` / `schemas` test fixtures into a dev/test-only location
   that lower packages can read.
2. Retarget the `Schema.*` test helpers to `Orbital.Artifact.Catalog` and the spec modules.
3. Move the remaining `Contracts.Inference` rules (the execution_report and result_artifact wrappers,
   candidate_refresh, accepted_planning_state, proposed_contact, study_benchmark,
   manifest_field_reference) to their owners' `ArtifactCatalog.infer/2`.
4. Move the STAY-MINE rows of the `G4b*_test_classification` files to their lowest packages.
   **Done when** orbital_dynamics' test dir holds only tests of top-package modules.

## P5b: Spec-engine per-field checks · L · deps: M4
1. Add a per-field semantic check facility to the `Orbital.Artifact.Spec` engine. Turn the campaign
   repair `source_*` table (BF5d) into spec fields, keeping the exported schemas.
2. Declare the nested row shapes in the plan and repair specs, then prune the score,
   target-commitment and replacement-ranking Checks (C6u2 method).
3. Prune the strategy Checks.
4. Remove `package_callbacks/0` and the function-argument injection in the manifest and package
   contracts.

## P5c: Small leftovers · S · deps: M4
1. Add smoke tests to orbital_link, orbital_cadence and orbital_contacts.
2. Rewrite the top-package README for its post-decomposition role.
3. Move the four campaign_evidence top-level helpers under `Common` (BF5c).

## P5d: ◆ campaign_evidence split analysis · M · deps: M4
Read-only. Propose a split of orbital_campaign_evidence (about 94K lines) into cohesive packages, like
G1 did: a module-to-package map, the dependency order, the expected sizes and the risks. Output goes to
`refactor/analysis/P5d_*`. The orchestrator reviews it and accepts or rejects it.

## P5e: campaign_evidence split ■ · L · deps: P5a, P5b, P5c, P5d (accepted)
Execute P5d's map (`refactor/analysis/P5d_split_report.md`, section 7) with the DEC-ORCH-4 variant: the
replanning-only body goes to a new package `orbital_replanning_evidence`. Renames are applied directly,
since nothing else runs alongside it.

## P5f: Strategy Checks and the last callback injection · L · deps: P5b (added after P5b PARTIAL)
1. P5b step 4: declare the strategy and eligibility object shapes with enforced constraints, then prune
   the strategy Checks. Verify with the `campaign_strategy.v4` slow snapshot.
2. Remove the remaining `callbacks:` keyword-list injection (activity facets, contacts, timeline).
Runs alongside P5e. Whichever node finishes second merges integration before reporting.

## P5g: Finish strategy Checks · M · deps: P5f (added after P5f PARTIAL)
1. Make the spec engine enforce `pattern` and `oneOf` on `:json_term` fields, or declare those shapes
   as typed fields. The exported schemas must stay unchanged.
2. Prune the roughly 25 remaining primitive steps of the strategy Checks: the registry,
   counterfactual, evidence bindings, thresholds and blockers.
3. Split `CampaignStrategyProducedSurfaceContracts` (about 3870 lines) and
   `StrategyRecommendationEligibilityContracts` (about 1250 lines) into cohesive modules of about
   800 lines or less.
4. Commit a slow-test timeout that lets `mix test --include slow` pass on this machine.

## M5: Phase-5 milestone · deps: P5e, P5g
Full suites; the oracle against integration from before phase 5 and against the baseline; `--strict`;
the READMEs of new packages; `refactor/milestones/M5.md`.

---

# Bug-fix batches (BF-n)

The orchestrator creates these after milestones from BUGS.md triage.

- Scope: a list of bug ids.
- Gate: the standard gate, plus the tests named in those bugs.
- Each fixed bug's entry is updated to `Status: fixed in BF-n`.


## P5h: Top-package data and test-support names · M · deps: M5 (closes the M5 "remaining ideas")
1. Move `IdentityScopes` and the `schema_validation_report.v1`, `schema_validation_batch_report.v1`,
   `schema_migration_report.v1` and `capability_catalog.v1` contracts below the top package, where
   their consumers allow. Then move the tests this frees (about 35, P5a).
2. Rename test-support modules in lower packages that still carry `OrbitalDynamics.*` names.
3. Register `scheduler_handoff_manifest.v2` where cadence's validation can see it without an upward
   runtime dependency.

## P5i: Evidence grid shrink and dep trim · M · deps: M5
1. Shrink the evidence family×stage grid by declarations (P5d section 4, about 8–12K lines). Behaviour
   and artifacts stay unchanged.
2. Trim orbital_replanning_evidence's single-use deps (lineage, governance, resources) where cheap.

## P5j: Pressure-event tables · M · deps: P5i (added after P5i PARTIAL)
P5i's plan for item 1c: merge the remaining 2-copy pressure helpers, then turn the event-field maps of the 13
`*_pressure_events` into tables over one engine, one family at a time. Expect about 1–2K lines.
P5i measured that P5d's 8–12K estimate does not hold (DEC-P5i-*), because the grid is per-family logic.

## M5b: Re-verify · deps: P5h, P5j
Full suites, the oracle, `--strict`, and an M5 addendum.

## P5k: Feedback event tail helper · S · deps: M5b (DEC-ORCH-5)
Factor the shared tail of the multi-kind pressure and feedback event builders in orbital_replanning_evidence
(realized feedback, operational timeline, timeline diff, `*_feedback_events`) into a helper or engine. P5j
proposed this. Prove equality with P5j's snapshot and fuzz scripts.

## P5l: Validation facade builders below the top · M · deps: M5b (DEC-ORCH-5)
Move the builders behind the `OrbitalDynamics.Validation` facade (model_acceptance_report,
safety_case_summary, schema_migration_report, backend_acceptance_*) to their lowest owners, keeping the
facade delegating. Then move the roughly 20 tests this frees (P5h).

## M5c: Re-verify · deps: P5k, P5l
