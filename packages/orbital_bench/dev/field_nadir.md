# Moving nadir on independent arcs

## Registration before scoring

Host experiment only. Keep the [recorded observation](observation.md) and authority unchanged. Apply the [navigation review](../../../docs/feature_set/shared_rust_gnc_navigation_review.md) to the [late acquisition](nadir_convergence.md) with the [field and correlated receiver](../../orbital_estimation/docs/force_fidelity.md).

## 1. Claim under test

The L moving walk (hold until 120 s, 60 s slew/wait/ramp ending at 180 s, nadir through 370 s. accepted corrections
at 60 s and 120 s required before acquisition at 180 s) with the correlated filter **G** and the **16×16** field,
on the four independent padded full-force arcs **A–D**, seconds 0…370, nominal zero EOP, labelled
`ReferenceStandIn` attitude estimate unchanged. Orbit state gives no attitude knowledge. Truth reaches only
synthesis (fixes, plant) and the independent scorer. never the filter, planner, controller, evidence or shadow
decision.

## 2. Structure

- **Generic orbit source, observation-local.** A small sealed generic in the observation crate with associated
  workspace, fix type and perturbation. it exposes the underlying `Navigator` for existing tag/estimate/kinematics
  calls. Implementations: K0 `Navigator<S>` (unchanged behaviour) and `Augmented<S, Cache<'a>>`. One workspace per
  walk (no duplicate `nav::Scratch` beside the G `Workspace`). Navigation gains at most read access to the cached
  polynomial. No new abstraction in navigation.
- **K0 stays** as the exercised regression and paired timing control. All 13 existing moving selectors, baseline
  and estimator tapes and fixtures remain bit-identical.
- **G measurements.** Typed state-only fixes on the synchronous minute grid. mismatched recorded tags rejected.
  G initializes from the first measured PV at 0 s (never assimilated twice, does not count toward the two
  corrections).
- **Planner.** Prior-only geometric planning with `Navigator::candidate` and the same `Cache`, uncorrected
  restarts per minute. no G covariance, no acceptance counts, no future fixes. PV tolerances 0.25 km / 0.001 km/s.
- **Versioned field input.** A new versioned input record (new magic/version. NDR v1 untouched) carrying: version,
  degree = order = 16, GM, R, field origin as the actual GPS epoch (2026-01-06 UTC + 4 s padding + index·7200 s),
  J2000→body axes at origin, the normalized pairs from the committed `goce20.gfc` via the existing ground loader,
  and the G receiver model (white, stationary, ρ). Plan and navigator are built from the same record inside the
  walk. no checksum. Grant remains scenario-relative.
- **Construction errors reject the entire input** before any tick or command (malformed, version, degree/order,
  epoch mismatch, range, overflow, field support not covering the plan through `END` and collection). Runtime
  refusals latch with zero torque and unknown pointing.

## 3. Domain and analytic bounds (re-registered)

- The prepared rows give C r ∈ [7177.46, 7178.14] km. D |u| < 0.058 km/s over the interval. Expand the upper radius of the
  padded box to 7,300 km with the same padding. re-derive b, |u|, |v|, travel, basis rotation, K, |a_T|, |a_N|,
  |j_N|, |q′|+|p′| < 10 µdeg/s² and |ω_r| < 0.0014 rad/s using the `guidance.rs` dp/dq expressions, with the field
  terms included. Other bounds change only where the field requires it.
- **Causal residual cap at each commit, before use:** bound the fitted quadratic residual acceleration over the
  minute (midpoint norm + 30 × derivative bound, or an equivalent triangle bound) ≤ 1e−6 km/s², and its derivative
  (affine. max norm at the endpoints) ≤ 1e−8 km/s³. Violation → `Domain`, latched.

## 4. Cases (registered)

Nominal representatives on all four arcs at white (5 m, .05 m/s) seed zero, plus correlated (5, .05, .9, 900) on B.
Negative cases on A, each with a single unambiguous cause.

| Case | Expected |
|---|---|
| Nominal (hold, slew, nadir) | 300 s defer, 360 s execute, containment |
| Accepted corrections 180/240/300/360 | jump recorded, right side rechecked, tracking continues |
| Missing acquisition fix (180 s) | PV bit-identical to the diagnostic left limit. cache refit may change rate/acceleration: require the delivered right side to pass the hard screens and jumps ≤ .01 µdeg/s and ≤ .001 µdeg/s² (force-study limits). executes |
| Missing 300 s | prediction delivered and screened. collection rules unchanged |
| Rejected or missing fix after acquisition | delivered prediction screened. no qualifying effect |
| Missing 60 s / rejected 120 s / early gate at 120 | refused at acquisition (`Unconverged`), zero torque, unknown |
| Complete outage | inclusive 300 s valid. explicit query just after the 300 s commit at +1 ns is expired. latched. inhibits at 360 |
| Changed cleared PV at index 1 (180 s) | refused at acquisition |
| Beyond-tolerance correction at 360 | refused from that join |
| Infeasible join: pose 0.02°, rate 20 µdeg/s | refused at acquisition |
| Between-tick cone at 365.5 s | integer rays clear, interval refused, 360 unknown |
| Field-residual cap exceeded | `Domain`, latched |
| Invalid field record / coverage | whole input rejected before any tick |
| Old fixed adapter with nonzero derivatives. stale/invalid stand-in. nonfinite | as baseline |

**Nominal cone:** before scoring, confirm from plan geometry alone (no truth) that the existing 10° cone about
inertial +X is clear on all four arcs. If not, replace it for all arcs by one deterministic plan-relative safe cone
fixed now as: axis opposite the acquisition-endpoint boresight, 10° radius. Record which was used.

## 5. Experiments (fresh seeds)

Receiver cells: 4 arcs × 16 mandatory points (all four white endpoint pairs. (5,.05) and (2,.02) at
f ∈ {.5,.9} × τ ∈ {60,300,900}). Receiver study sampler (white + Gauss–Markov per component per epoch). attitude
stream at seed + 10,000 as before.

- **Acquisition sweep:** 16,384 attempts per cell, seeds from 7,000,000. Uses the actual planner, G transitions,
  left reference at 180 s and the two-correction gate. may skip the plant and unrelated ticks. A test shows
  equivalence of the sweep's discrete outcomes and reference bits against full walks. Score only the
  pre-correction prediction. Fail = any of 5,000 µdeg, 1 µdeg/s, 0.1 µdeg/s². Pass cell: failures ≤
  ⌊0.002·reached⌋ (exact integer threshold). Refusals stay in availability. Report one-sided 95% Wilson upper
  limit (z = 1.6448536) descriptively. availability uses two-sided (z = 1.959964).
- **Closed loop:** 256 runs per cell (16,384 runs), seeds from 8,000,000, to 370 s. Each cell is a nominal block.
  Hard screens with zero misses: every delivered sample from acquisition onward, including predictions delivered on
  missing fixes. both sides of every join. the diagnostic left limits at 240/300/360 s. Two-sided 95% Wilson lower
  endpoint ≥ 0.95 for execute at 360 s among independently eligible runs. acquisition losses and failed containment
  stay in the denominator.
- **Worst histories:** for each cell, the worst reached acquisition history per component is replayed through the
  full closed loop (deduplicated), held to the same hard delivered screens, reported separately and not pooled into
  the nominal Wilson.

## 6. Scoring (independent)

- **Reference reset:** independent RK4 at 1/8 s of K0 plus the actual committed quadratic, evaluated at correct
  elapsed times through the pre-join endpoint. measured reset < 1 µdeg and < 1 µdeg/s (charged through W and growth).
- **Truth:** full-force integer-second states with independent differentiated axes (five-point stencils, strides 1
  and 2 agreeing). Physical APE over each second bounded by that second's initial error + relative speed·dt +
  (plant acceleration bound + 10 µdeg/s²)·dt²/2. Check the acceleration assumption on every row and sub-second by
  interpolation/stencil convergence (cf. NAIF SPK type 12 Hermite). Relative E checks subdivided by bisection to depth
  12 as before. unresolved fails.
- Independently evaluate resource/time margins, knowledge and clearance. Permissive difference = an execute failing
  relative tracking, APE, keep-out or those independent checks. require zero.
- Report: per-cell reached/refused/failures, Wilson limits, component RMS, p99/p99.9/max with seeds, first and
  worst histories, both join sides, settling, peak tracking (Motion/nadir), wheel torque/momentum margins against
  0.02 N m / 0.2 N m s, clips, stops, first divergence. Old scorer results unchanged.

## 7. Go / no-go

**Go** requires every cell passing acquisition, zero hard misses (delivered, later diagnostic, worst-history
replays), zero unresolved and permissive, availability in every block, exact replay, x86-64 agreement and all
budgets. Otherwise **no-go** for the registered claim. report passing cells and the cross-arc intersection without
re-ranking or tuning. Empty or always-defer fails. Passing adopts nothing.

## 8. Replay and bytes

Use the [force study](../../orbital_estimation/docs/force_fidelity.md) archived prepared inputs exactly (axes, coefficients, full0..3, native gravity build). Commit only a
small prepared subset (field record, axes, the minute PV rows synthesis needs) and digest pairs, < 20 KB new
fixture bytes. representative recordings regenerate at test time. Exact replay standalone, local Port and two
loopback BEAM workers, with fixture reads and network denied as before. Linux x86-64 (container) on identical
prepared inputs reproduces every committed and regenerated recording. continuous summaries within 1e−9 abs +
1e−10 rel, discrete outcomes exact. Independent arc regeneration need not be bitwise (previous 1.32e−11 km).

## 9. Budgets (M1 Pro release, host screens only)

| Item | Budget |
|---|---|
| G-L walk | ≤ fixed baseline + 500 ns/tick. seven alternating warmed medians. fixed, K0-L, G-L in one executable |
| Assessment preflight, timed alone | ≤ 5 µs |
| Whole assessment/correction tick | ≤ 20 µs. worst samples reported |
| Walk allocations | 0 |
| Mutable state + scratch (single associated workspace) | ≤ 16 KiB, excluding the immutable field table |
| Field table | ≤ 8 KiB |
| Navigation partitions (persistent / scratch / stack) | 1024 B / 4096 B / 2 KiB, closed-link audit preserved |
| Each hot-walk release frame | ≤ 8 KiB |
| Whole-step stack on the linked host build | ≤ 8 KiB. cold decode, construction, host serialization reported separately |
| Input row / output row | ≤ 512 B / ≤ 2,048 B |

Report query, prorated minute predict/correct, guidance and evidence separately, and the navigation share per second
against the review's informational 200 ns figure (not a gate). Report Monte Carlo cost per seed. If a budget fails,
refactor rather than shave.

## 10. Out of scope

E/D arms. combined replay. attitude estimation and paired gyros. shadow evaluator, SHDW or ground API changes.
anisotropic inertia, stored momentum, disturbances, wheel faults beyond gain in [0,1]. new gravity data, measured
EOP, tides. receiver models beyond the 16 mandatory points. covariance in admission. an innovation jump bound
(collections spanning a join stay unknown). hardware/target timing. any authority.
