# Scope after the navigation, receiver and force fidelity studies

For current decisions see the [integration review](shared_rust_gnc_integration_review.md).

**28 December 2026.** Permit one separate simulated moving observation
with 16×16 gravity and the correlated orbit filter G. In parallel, test
attitude estimation and tracking together on the fixed hold. **Hold
combined replay.** Orbit state supplies no attitude knowledge.

This updates the [study review](shared_rust_gnc_study_review.md) under the
[shared Rust decision](shared_rust_and_flight.md#expansion-after-review).
Keep the recorded observation, supplied estimates and references, ground
APIs, artifact identity, retry and resume. Elixir/OTP owns distributed
execution. Shadow recommendations have no effects. Command authority and
the [activation gate](v4_activation_gate_decision.md) remain unchanged.

| Area | Decision | Next evidence |
| --- | --- | --- |
| [Orbit navigation](#orbit-navigation) | Permit G in the host experiment only. | Reproduce the acquisition result on independent arcs in the moving recorder. |
| [Moving nadir](#moving-nadir) | Keep two preceding corrections. | Check delivered references, clearance and physical tracking through real corrections. |
| [Attitude knowledge](#attitude-knowledge) | Keep the supplied estimate. | Validate the independent camera datum and coverage before extending the hold. |
| [Paired gyros](#paired-gyros) | Diagnostic only. | Check common faults against independent rate evidence before considering isolation. |
| [Shadow decisions](#shadow-decisions) | Hold. | Require zero permissive differences under fixed-error and fault stresses. |
| [Recovery and timing](#recovery-and-timing) | Hold recovery policy and retain host timing screens. | Verify rotor and drive delivery before review. Instrument the next timing miss. |
| [Combined replay](#combined-replay) | Defer. | Require both study decisions, versioned field inputs and whole-path budgets. |

## Orbit navigation

The [synchronous queries](../../packages/orbital_estimation/docs/navigation_derivatives.md#results-and-decision)
passed two white receiver cases. With [independent full-force arcs](../../packages/orbital_estimation/docs/receiver_envelope.md#results-and-decision)
no receiver point passed across all four arcs using the original J₂ model
(K0). At identical position and velocity, omitted forces alone caused
1.398 µdeg/s of rate error at 550 km against a 1 µdeg/s screen.

The [force comparison](../../packages/orbital_estimation/docs/force_fidelity.md#results-and-decision)
isolated nonzonal gravity as the largest contributor there. The cheapest
passing field was 16×16. With G it passed all 64 arc and receiver pairs.
The worst fixed-state rate residual was 0.149 of 0.20 µdeg/s. The remaining
0.051 µdeg/s is comparable to the illustrative 0.023–0.106 µdeg/s RMS
tail above degree 20. That estimate cannot bound peaks.

Limit the experiment to arcs A–D, the 20×20 reference with environmental
forces, nominal zero Earth orientation parameters and seconds 0–1800.
Before extending that claim, [repeat the comparison][field] over more
epochs and longer spans with independent higher-degree gravity, measured
Earth orientation and time-variable terms. Measure the frozen-axis horizon
and repeat fixed-state, acquisition, coast and cost checks.

Keep K0 and inclusive expiry 300 s after last acceptance in the baseline.
Do not broaden receiver assumptions. Correlation times remain synthetic.
The [consistency results](../../packages/orbital_estimation/docs/force_fidelity.md#paired-receiver-results)
show low normalized estimation error squared for G. Keep covariance out
of admission. First compare timestamped inertial fixes with independent
orbits for bias, correlation, jumps, editing and gaps. Check component
coverage under force errors. Both data needs require owner approval and
caller-supplied inputs. Libraries never fetch them.

## Moving nadir

The [subsequent moving field experiment](../../packages/orbital_bench/dev/field_nadir.md)
passed all 64 cells within this host scope. The separate
[stored momentum experiment](../../packages/orbital_bench/dev/disturbed_nadir.md)
passed moderate loads through 0.005 N m s radial bias on all four arcs.
Moderate caps of 10–12 µN m passed at those biases. All tested profiles
at 30 µN m or more deferred, with no tests between 12 and 30. The
0.5 A m² residual dipole assumption dominates the upper budget,
contributing 25.5 µN m of the declared 30–37 µN m on every arc.
Keep combined replay and broader
tracking claims deferred.

**First priority.** [Regenerate the moving observation][moving] with G,
a labelled supplied attitude estimate, three-axis feedback and the same
hold, slew and nadir sequence. The [first attempt](../../packages/orbital_bench/dev/moving_nadir.md#results-and-decision)
missed two pre-correction rates at 120 s despite passing all delivered
rows. With [two preceding corrections](../../packages/orbital_bench/dev/nadir_convergence.md#results-and-decision)
the matched J₂ trial had zero misses in 16,329 reached acquisitions.
The worst rate was 0.987 µdeg/s, only 1.3% inside the screen.

Require acceptance at 60 and 120 s before acquisition at 180 s. The fix
at acquisition cannot qualify the run. Use causal, synchronous recorded
estimates only. Test missing and rejected fixes, outage, expiry and
infeasible joins. Latch refusal with zero torque and unknown pointing.
Bind ground clearance to actual inputs. Check both sides of every join
and enclose motion between ticks. Keep collections spanning another join
unknown until a bound on accepted innovations covers pose and rate jumps
and preserves continuous clearance and tracking.

For this experiment only, replace the previous hard check on every
diagnostic left limit at acquisition with the [receiver study rule](../../packages/orbital_estimation/docs/receiver_envelope.md#registration-before-scoring).

- Run at least 16,384 fresh attempts per arc and mandatory receiver point.
  Before the acquisition correction, allow at most two failed histories
  per thousand reached acquisitions in each cell. Retain refusals in
  availability. Report the one-sided 95% [Wilson upper limit](https://itl.nist.gov/div898/handbook/prc/section2/prc241.htm)
  separately. The closest G pass, 30/16,384, gives about 2.47 per thousand
  at that limit. The empirical screen gives no population guarantee.
- Score both sides of each join separately. Require every delivered
  closed-loop sample, including a prediction delivered on a missing fix,
  to stay within
  5,000 µdeg rotation, 1 µdeg/s rate and 0.1 µdeg/s² angular acceleration.
  Keep the other diagnostic checks. Include the worst histories alongside
  preregistered blocks. Never select usable samples by truth. Even zero
  misses in 256 independent runs gives a one-sided 95% binomial upper
  limit of 1 − 0.05^(1/256), about 3/256 or 1.2%.
- Require continuous physical containment and zero permissive differences
  against independent ground scoring. Report settling, saturation and
  wheel margins separately from reference error. Keep the [availability
  checks](../../packages/orbital_bench/dev/nadir_convergence.md#closed-loop-and-decision)
  including acquisition losses and a 95% Wilson lower endpoint of at least
  0.95 among independently eligible runs in each nominal block.

## Attitude knowledge

**In-use reference — conditional only.** The [independent camera study](../../packages/orbital_bench/dev/attitude_crosscheck.md#results-and-decision)
admitted and executed 256/256 nominal holds per arm with a synthetic
precision reference. It refused all tested persistent offsets from
6 arcseconds and detected all 12 arcsecond targets within four pairs.
Some 6.06 arcsecond changes escaped. The narrow camera failed nominal
availability. Retain the supplied estimate and defer combined replay.

**Independent verification — no-go.** The [site metrology study](../../packages/orbital_bench/dev/tracker_verification.md#results-and-decision)
contained all four 6 arcsecond boundary orientations and recovered
256/256 eligible executions in each. All post-verification shifts
escaped detection. At 192 arcseconds every execution breached the
knowledge grant. Require an independent in-use reference and retain
the supplied estimate.

**Matched decision — no-go.** The [matched study](../../packages/orbital_bench/dev/matched_estimators.md#results-and-decision)
recovered 256/256 nominal eligible executions with lower noise and a
damping-aware speed bound. At each high alignment and spatial mismatch
it recommended execution 256 times outside the knowledge grant. A
constant measurement rotation is indistinguishable from attitude offset
on this hold. Require independent calibration evidence, tests at the
claimed limits and continuous containment before review.

**Original scope, independent of navigation.** [Compare matched designs][attitude]
on the recorded identity hold. In the [estimator trial](../../packages/orbital_bench/dev/estimator_observation.md#results-and-decision)
all 256 nominal runs per arm met true pointing. Neither arm recommended
execution in any of 244 eligible runs. Nominal valid samples stayed within
the reported knowledge radius, but 4,770 of 86,504 exceeded the 15,000 µdeg
grant. Median radius at assessment was 23,540 µdeg. The 10,463 µdeg roll
estimate was an unscored design calculation. Tracking also failed
independently. Its acceleration term alone had median 1,407,375 µdeg.

Freeze matched tuning and justified allowances for roll noise, alignment,
bias and spatial error. Compare direction-aware or statistical tracking
with the existing recurrence. Separate [instantaneous knowledge error](https://ecss.nl/item/?glossary_id=635)
from physical pointing and window coverage. Declare axes, confidence,
age and drift. Retain the [registered scoring criteria](../../packages/orbital_bench/dev/estimator_observation.md#scoring-and-decision)
including useful nominal availability, continuous containment across
stresses and zero permissive differences. Measure acquisition, reset,
reacquisition and false-valid time separately. Empty exposure and
always-defer fail.

### Paired gyros

The [matched fault tests](../../packages/orbital_bench/dev/matched_estimators.md#acquisition-drift-and-fault-exposure)
retained twelve seconds of valid exposure to common steps and lost
5,120 seconds of healthy primary output per secondary onset in each
paired design. Keep M3 diagnostic only. The [fault recordings](../../packages/orbital_bench/dev/estimator_observation.md#acquisition-and-paired-faults)
show first-packet detection of large primary steps. Without monitoring,
one escaped step gave 633,224 µdeg actual error against 26,569 reported.
M3 missed every common step and suppressed a healthy primary for 5,120 s
per secondary onset across the runs. Repeat matched faults and delayed
returns with calibrated noise. Compare detection delay, exposed time,
false suppression and recovery. Require independently trusted fault
information before testing isolation. No channel selection or standalone
integration follows from disagreement.

## Shadow decisions

Keep the [shadow evaluator](../../packages/orbital_resources/docs/shadow_decision_contract.md)
unchanged. The [matched tracking comparison](../../packages/orbital_bench/dev/matched_estimators.md#fixed-tracker-errors)
exposed permissive decisions despite passing both nominal dropout tests.
Hold combined replay. In the earlier trial universal deferral gave no
permissive opportunity. The
[conditional drift projection](../../packages/orbital_bench/dev/estimator_observation.md#conditional-collection-hand-off)
ends at the next fix or discontinuity. The nominal loss comparison had
no comparable samples. Common steps defeated all 2,304 coasting samples
per arm. Require unknown coverage to fail closed. Before reconsideration,
verify outward rounding, validity and independent containment through
collection on the attitude study's eligible executions and fault cases.
Keep the [independent safeguards](../../packages/orbital_resources/docs/shadow_observation.md#independent-safeguards)
and separate approval requirements for any increase in authority.

## Recovery and timing

No new rotor or drive evidence changes the [reopening criteria](shared_rust_gnc_study_review.md#recovery-and-timing).
Keep the recovery adapter test-only. Verify rotor momentum error at or
below 0.00001 N m s, sample timing and independent drive health under
delay, stuck indications and shared gaps. Repeat tracking at measured
limits before policy review. Defer unloading and the executive.

Retain the [host latency screen](../../packages/orbital_bench/dev/recording_latency.md#decision).
Capture CPU time, context switches and page faults at each miss and
repeat isolated cases. Measure scheduling and deadlines separately on
representative hardware before making target claims.

## Combined replay

Require positive reviews of both studies first. The moving study must
cover corrections, refusals and expiry. The estimator must supply useful
nominal availability with containment through collection. A stand-in
attitude run answers only the moving study question.

Ground must version coefficients, gravitational parameter, radius, epoch
and initial rotation with the plan and verify window coverage. Reuse
[Field and Cache](../../packages/orbital_estimation/native/navigation/src/gravity.rs)
and the [tagged kinematics and refusal interface](../../packages/orbital_estimation/native/navigation/src/lib.rs)
(`TagV1`, `Kinematics`, `Unusable`). Rebuild the cache from configuration
and each committed estimate. The [field model](../../packages/orbital_estimation/docs/force_fidelity.md#field-and-query-costs)
needs support through 1860 s to fit the last polynomial. Queries past
1800 s return `Horizon`. Out-of-range steps return `FieldHorizon`.

Freeze budgets for the complete consumer before combining paths. The
linked host measurements for G used 984 B persistent and 4,080 B scratch,
leaving 16 B scratch and 224 B stack margin. No allocations occurred.
Mixed queries took 155 ns and prediction/correction took 3,066/4,545 ns,
within separate 200 ns and 10/20 µs limits. Including one correction per
minute gives 231 ns per second of trajectory, above a combined 200 ns
ceiling. Measure actual combined ticks, assessment peaks, allocations,
stack and scratch. Timings from different walks cannot simply be added.

Limit claims to one host and the [isotropic plant](../../packages/orbital_bench/dev/moving_nadir.md)
with zero initial total momentum and no external disturbance. After the
moving study reports, [test broader plant assumptions][plant] before
extending tracking claims. Bound anisotropic inertia, stored momentum and
environmental torques. Inject reversal, runaway and impulses and verify
containment independently. This extension need not precede a repeat
within the original plant limits.

## Study rules and reproduction

Freeze inputs, budgets and pass criteria before scoring. Only the plant,
sensor simulation and independent scorer may see truth. Preserve all
failures and the first divergence. Replay identical recordings standalone,
locally and on two BEAM workers. Require exact same-build results and
[exact discrete outcomes with declared continuous tolerances](shared_rust_and_flight.md#numerical-identity)
across profiles. Each study ends with a separate go/no-go review.
A failed gate retains the baseline. No hardware or mission readiness follows.

At base `5d4bb1b02` both crates passed and the nominal release output
matched byte for byte. Run from the repository root.

```sh
cargo test --locked --offline -p orbital_bench_observation -p orbital_estimation_navigation
cargo build --release --locked --offline -p orbital_bench_observation -p orbital_estimation_navigation
dir=packages/orbital_bench/native/observation/fixtures
target/release/orbital_bench_observation nominal "$dir/input.bin" | cmp - "$dir/output.bin"
```

Replaying the [archived minute input](../../packages/orbital_estimation/docs/navigation_derivatives.md#results-and-decision)
also reproduced the 10,423-byte K0 exchange and its
[SHA-256 digest](../../packages/orbital_estimation/docs/receiver_envelope.md#host-cost-and-replay). The archive is separate from the repository.
Grid, placement and cost results above come from the linked studies.

[moving]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Track%20moving%20nadir%20with%20the%2016%C3%9716%20correlated%20navigator%20on%20independent%20full-force%20arcs%22
[attitude]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Compare%20matched%20estimator%20designs%20against%20justified%20knowledge%20and%20tracking%20allowances%22
[plant]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Bound%20stored%20momentum%20and%20disturbances%20before%20broadening%20moving%20tracking%20claims%22
[field]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Confirm%20the%2016%C3%9716%20nadir%20field%20choice%20against%20independent%20higher-degree%20gravity%20and%20measured%20Earth%20orientation%22
