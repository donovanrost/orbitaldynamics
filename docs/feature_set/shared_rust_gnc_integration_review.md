# Scope after the moving observation, attitude verification and disturbance studies

**28 December 2026. Hold combined replay.** Start two host studies in
parallel. Derive a moving tracking bound that leaves room for estimated
attitude uncertainty. Test attitude knowledge independently through the
slew and collection. Both must pass at the **same** knowledge and rate
levels before one combined simulation may proceed.

Keep every supplied estimate and reference in the recorded baseline.
Orbit state provides no attitude knowledge. The moving study used a
supplied attitude estimate. The camera study used a fixed demand. At the tested
moderate caps of 10–12 µN m, substituting the camera study's forecast
into the moving calculation forces deferral even at zero measured
separation and relative speed. The unloaded case remains open.

This updates the [navigation review](shared_rust_gnc_navigation_review.md)
under the [shared Rust decision](shared_rust_and_flight.md). Priority
below reflects the shortest path to one useful observation. Independent
work may proceed while the combined study waits.

| Priority and area | Decision | Next investigation |
| --- | --- | --- |
| 1. [Moving reference](#moving-reference) | Generated references for host studies only | [Prove a usable tracking bound on recordings][bound] |
| 2. [Attitude knowledge](#attitude-knowledge) | Precision camera conditional on a fixed hold | [Test a changing field][camera] alongside the bound |
| 3. [Combined replay](#combined-replay) | Blocked by both studies | [Compare estimate and plant changes in one paired experiment][combined] |
| 4. [Rate evidence](#rate-evidence) | Diagnostic only | [Test independent rate evidence][rate] in parallel |
| 5. [Wheel faults and timing](#wheel-faults-and-timing) | Hold recovery changes | [Measure independent detection and response][wheel] in parallel |
| 6. [Plant and loads](#plant-and-loads) | Moderate cases only | [Test directional loads][loads] in parallel |
| 7. [Orbit navigation](#orbit-navigation) | Retain the tested field for host studies | [Check higher degrees][field] after data approval |
| [Shadow decisions](#shadow-decisions) | No change in authority | Score every recommendation in the combined study |

## Moving reference

The [field trial](../../packages/orbital_bench/dev/field_nadir.md#results-and-decision)
passed all 64 arc and receiver cells with the correlated filter G and
16×16 gravity. The closest acquisition result was 29 rate misses in
16,384 histories just before correction, within the empirical allowance
of 32. The one-sided 95% [Wilson upper limit](https://itl.nist.gov/div898/handbook/prc/section2/prc241.htm)
was 2.399 per thousand, above the two-per-thousand screen. There is no
population guarantee. All 16,384 nominal and 173 selected histories
recommended execution at 360 s. No delivered reference missed a limit.

**Next, [test tracking feasibility][bound] on recorded moving inputs.** Use the
[disturbed recurrence](../../packages/orbital_bench/dev/disturbed_nadir.md#evidence-available-at-assessment)
as a control. Rework time lag, rate transport, future corrections,
inertia and momentum uncertainty, and speed growth over ten holds.
For example, retain each hold's growth and derive one conservative
coefficient covering every partial interval. Check the proof against
independent continuous scoring, including suppression, clipping and
wheel stops. Keep the 5,000 µdeg reference allocation.

Start with fixed-hold knowledge levels. Repeat at the measured moving
levels before proceeding. Report the largest tested torque cap with
positive margin at each set of levels. Require useful nominal availability under
the [combined screens](#combined-replay), positive margin, continuous
containment and zero permissive differences. If this fails, report the
limiting term and the angle and rate uncertainty the estimator would
need to achieve. Universal deferral fails.

Keep ground clearance tied to actual plan inputs. A collection spanning
a navigation correction remains unknown until accepted innovations
bound both pose and rate jumps and independent checks establish tracking
and clearance across the join.

## Analytic feasibility

The [moving consumer](../../packages/orbital_bench/native/observation/src/moving.rs)
requires exactly 50 µdeg of uncertainty and a 100 µdeg knowledge ceiling.
The [verified estimator](../../packages/orbital_bench/native/observation/src/candidate.rs)
adds B = 3,009 µdeg to the filter radius alone. Its
[settled-rate test and tracking calculation](../../packages/orbital_bench/native/observation/src/tracking.rs)
require the identity hold. Even if a separate experimental grant allowed
15,000 µdeg of current knowledge error, future fixes under that
hypothetical allocation would cost at least
K = max(D(j), 15,000 + B) ≥ 18,009 µdeg from the first hold.
D is conditional drift and expires at a fix or discontinuity.

Consider an optimistic substitution into the published recurrence.
Set measured separation, relative speed and estimated momentum to zero.
Use the [verified median](../../packages/orbital_bench/dev/tracker_verification.md#closed-loop)
k = 3,699 µdeg and [settled L rate allowance](../../packages/orbital_bench/dev/matched_estimators.md#availability-and-limiting-terms)
R = 503 µdeg/s as illustrative inputs. Motion has yet to justify R.
With torque cap T in N m, start X = k and V = V₀ = R + 1.
Use K = 18,009 throughout. Compute the constants once and repeat the
last three lines ten times, updating X before V.

    M = 180e6/π
    H = L = .0005 + 10T
    G = .0014 M L / 2
    b = .0014 + H/2
    A = ceil((.01(X+K) + .16R + .002(V+R) + 24 + M T/4 + G + R H/2 + b V)/(1−b))
    X ← X + V + ceil(A/2)
    V ← V + A

The [shadow calculation](../../crates/orbital_resources_shadow_observation/src/lib.rs)
uses the final growth for the whole window. At zero age the tracking
charge is E = k + 10V₀ + 50A₁₀ in µdeg. Continuation requires
V₁₀ + 80,215 + R below 114,590 µdeg/s.

| T (µN m) | k | R | A₁₀ | V₁₀ | Continuation | E (must be below 45,000) |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 0 | 3,699 | 503 | 559 | 4,781 | 85,499 | 36,689 |
| 10 | 3,699 | 503 | 776 | 6,501 | 87,219 | 47,539 |
| 12 | 3,699 | 503 | 820 | 6,848 | 87,566 | 49,739 |
| 0 | 3,009 | 463 | 535 | 4,563 | 85,241 | 34,399 |
| 10 | 3,009 | 463 | 752 | 6,283 | 86,961 | 45,249 |
| 12 | 3,009 | 463 | 796 | 6,628 | 87,306 | 47,449 |

The last three rows drop covariance and random walk, rounding even
149 + 3.77 × 10⁶ × .005/60 down to 463. All terms increase or stay
constant with the inputs in this domain. In 1 µN m steps from zero,
the first failing cap is 8 µN m at the illustrative hold values
(E rises from 44,289 to 45,389) and 10 µN m at the floors (44,199
to 45,249). Holding K at today's k would omit future fixes.

This rules out direct substitution at the tested moderate caps of
10–12 µN m. The zero-load calculation leaves 8,311 µdeg at the hold
values before charging measured errors and momentum. It establishes
neither unloaded availability nor a physical tracking limit. The
existing 100 µdeg grant still excludes the estimator at any load.

## Attitude knowledge

Keep the supplied estimate. On the identity hold, the
[matched L estimator with damping-aware tracking T1](../../packages/orbital_bench/dev/matched_estimators.md#results-and-decision)
recovered nominal availability but recommended execution outside the
knowledge grant in all 512 high fixed-error trials. A constant tracker
offset can look like initial attitude error. With a stable ±2″ per-axis
datum, [independent verification](../../packages/orbital_bench/dev/tracker_verification.md#results-and-decision)
supported the tested 6″ boundary orientations. Later shifts escaped.
At 192″ all 256 recommendations breached the grant per monitor setting.

The [in-use precision camera P](../../packages/orbital_bench/dev/attitude_crosscheck.md#results-and-decision)
passed 256/256 eligible nominal holds per gyro setting. Narrow N passed
only 178. P detected every 12″ absolute target within four pairs, yet
37 of 256 late 6.06″ changes escaped. A matching 2″ per-axis camera bias
masked all 256 tested 6.06″ residuals. The P datum of .25″ per axis is
synthetic. Agreement cannot verify it. See the
[alignment observability analysis](https://sites.utexas.edu/near/files/2017/04/Star_Tracker_State_Observability_journal.pdf)
and [relative and common alignment evidence](https://ntrs.nasa.gov/citations/20040171520).
A physical claim needs independent payload-to-body metrology.

**Next, [test P on a changing field][camera].** Replay the same A–D
hold, slew and nadir trajectories and seeds in a separate sensor study.
Register datum drift, weak roll, smear, rate, gyro scale and misalignment,
and [field, pixel and measurement time errors](https://ecss.nl/wp-content/uploads/2019/05/ECSS-E-ST-60-20C_Rev.2%2815May2019%29.pdf)
as synthetic stresses. At the 1°/s slew limit a millisecond of relative
timing error costs 3.6″ against a 6″ cap. Compare simultaneous pairs
with gyro propagation across unequal epochs.

The current batch uses samples 44–299. Admission at 300 s comes after
slew start at 120 s and acquisition at 180 s. Establish what evidence
permits control before admission and suppress unsupported requests.
Test staggered coverage around tracker outages, persistent changes,
in-cap losses, reset and reacquisition. Sample 370 arrives too late for
the present replay. Require freshness or conservative coverage through
the endpoint. Report the smallest detectable change, false alarms,
coverage gaps, valid exposure, k and rate allowance during motion.
Require useful nominal availability and independent containment through
collection under the registered grant and cost screens. A gap without
coverage must yield unknown.

## Rate evidence

Keep paired gyros diagnostic. [Common steps](../../packages/orbital_bench/dev/matched_estimators.md#acquisition-drift-and-fault-exposure)
left twelve valid seconds per run above the grant. Secondary steps suppressed
5,120 healthy primary seconds per onset across the paired runs.
[Compare an independent rate source][rate] against common and secondary
steps, including missing fixes and delayed returns. Register noise,
latency, detection delay, exposed time, false suppression and recovery
limits. Report a decision on isolation and its limiting term. Do not
select a channel. Retain common steps as explicit challenges outside
the combined claim.

## Plant and loads

The [disturbed trial](../../packages/orbital_bench/dev/disturbed_nadir.md#availability-and-physical-checks)
passed the diagonal (4, 5, 6) kg m² plant at the tested moderate caps
of 10–12 µN m through .005 N m s radial bias on all four arcs.
The .08 N m s normal-bias result was diagnostic. Every tested profile
at or above 30 µN m deferred. The .5 A m² dipole stress alone contributed
25.5 µN m to the upper budget. No intermediate cap was tested.

[Register directional loads][loads] from dipole and centre-of-pressure
geometry and sweep the gap. Separate sourced ranges from stress values.
Check full inertia with signed products and controller mismatch, friction
through zero speed, flexible and slosh residuals, repeated arcs and
unloading cost. Report the passing envelope and limiting term. An empty
envelope gives no go. Keep expansion independent of the moderate trial.

## Wheel faults and timing

Hold recovery changes. [Rated runaway before assessment](../../packages/orbital_bench/dev/disturbed_nadir.md#fault-limits)
latched on the next packet. All 1,536 onsets at 362 s latched at 363 s
yet breached both limits as torque continued. Reversal could escape,
body impulses never alarmed and every tested Y seizure breached both
limits. Inhibition alone cannot stop a drive that ignores zero torque.

[Pair independent rotor and drive indications][wheel] under delay,
reset, stuck indications and shared loss. Retain the [rotor accuracy
and timing tests](shared_rust_gnc_study_review.md#recovery-and-timing).
Repeat these challenges and measure detection, inhibition and physical
response. Require containment or refusal before crossing. Report the
fastest uncontained fault, linked stack and latency tails. Keep the
recovery adapter test-only and defer the executive.

Host assessment peaks exceeded 20 µs in the
[field](../../packages/orbital_bench/dev/field_nadir.md#whole-consumer-cost-and-replay),
[disturbed](../../packages/orbital_bench/dev/disturbed_nadir.md#replay-and-performance),
[verified](../../packages/orbital_bench/dev/tracker_verification.md#host-measurements)
and [camera](../../packages/orbital_bench/dev/attitude_crosscheck.md#cost-and-replay)
runs. The [matched study](../../packages/orbital_bench/dev/matched_estimators.md#host-cost-and-limits)
peaked at 19.916 µs. Keep CPU, switch and fault counters at each
miss and isolate repeats. Scheduling, stack under preemption and
deadlines require representative hardware.

## Orbit navigation

Keep K0 and its inclusive 300 s expiry in the baseline. The earlier
request for higher-degree confirmation before combining studies applies
to extending the field claim. Repeating A–D against the same 20×20
reference with environmental forces and nominal zero Earth orientation
parameters within 0–1800 s needs no extrapolation. Permit G there.
Keep [versioned field inputs and cache limits](shared_rust_gnc_navigation_review.md#combined-replay).

The [fixed-state residual](shared_rust_gnc_navigation_review.md#orbit-navigation)
left .051 µdeg/s of .20, comparable to the estimated tail.
[Repeat with independent higher-degree gravity][field], measured Earth
orientation and time-variable terms over longer spans and more epochs.
Measure the frozen-axis horizon. Repeat fixed-state, acquisition, coast,
memory and cost checks. Require retained margins or a revised field
choice with its cost. Keep covariance out of admission until timed fixes
against independent orbits establish bias, correlation, editing, gaps
and component coverage. Both data sets require owner approval and
caller supply. Libraries never fetch them.

## Shadow decisions

See the [fixed observation review](shared_rust_disconnected_review.md)
for the supplied-reference checks and limits on restart evidence.

Keep [SHDW](../../packages/orbital_resources/docs/shadow_decision_contract.md)
and all existing grants unchanged. In the combined study score knowledge,
tracking and [absolute pointing](https://ecss.nl/wp-content/uploads/2008/11/ECSS-E-ST-60-10C%2815November2008%29.pdf)
separately. Check outward rounding, age, drift and continuous coverage
against independent ground decisions. Unknown evidence cannot grant
permission. Score the original recommendation through 370 s even after
interruption. Require zero permissive differences. Recommendations
have no effects. Retain [independent safeguards](../../packages/orbital_resources/docs/shadow_observation.md#independent-safeguards)
and separate approval for any increase in authority.
Use the [single-grant restart checks](../../packages/orbital_resources/docs/shadow_continuity.md)
for simulated continuity. Keep independent high water and clock evidence
across resets and score the original assessment even when release is lost.

## Combined replay

After both positive reviews, permit [one combined host experiment][combined].
Reuse G, generated references and the verified L estimator with P.
Use the existing Tick with a current RecordedEstimate
tag, quality, validity, estimate and augmented radius. Pass the internal
forecast alongside it for tracking. Version the experimental grant
separately. Add no shared interface without a demonstrated need.

Pair supplied and estimated attitude by seed on unloaded P0 and the
moderate diagonal plant P2. Retain both comparisons for attribution.
The P2 estimate arm requires the new bound to clear the moderate caps.
If only P0 passes, limit the combined claim to the unloaded plant and
report P2 as a failed challenge. Retain the original control recordings.
Regenerate measurements after every
change in motion, then replay each recording. Require the 60 and 120 s
corrections before 180 s acquisition. Repeat the [field screens](../../packages/orbital_bench/dev/field_nadir.md#screens-and-decision)
including refusals, gaps and expiry. Collect from 360 to 370 s within
one correction minute. Require a two-sided 95% Wilson lower endpoint
of at least .95 over all 256 attempts per nominal block and report
independent eligibility separately. Require continuous relative tracking
below 45,000 µdeg and absolute pointing below 50,000 µdeg on executes,
zero unresolved intervals and zero permissive differences. Report
settling, saturation and wheel margins. Preserve out-of-scope faults
as challenges. No isolation or fault protection claim follows.

Freeze whole-path budgets before scoring. Require zero walk allocations,
at most 8 KiB linked application stack including playback and assessment
median at most 20 µs. Restructure on stack overrun. Set inclusive storage,
scratch and median tick budgets from a combined prototype. Measure the
complete walk and report assessment tails separately. Separate walks
share work and their timings cannot be added.

## Study rules and reproduction

Preregister inputs, limits and failure criteria. Only the plant, sensor
simulation and independent scorer see truth. Preserve failing seeds and
first divergence. Compare standalone, local and two BEAM workers with
exact same-build results, exact discrete outcomes and [declared continuous
tolerances](shared_rust_and_flight.md#numerical-identity) across profiles.
Keep Elixir/OTP distribution, ground APIs, artifact identity, retry and
resume. A failed gate retains the baseline. No change to the
[activation gate](v4_activation_gate_decision.md), command authority,
hardware readiness or mission integration follows.

At base `f5f3dcb58`, all 49 standalone representative outputs matched
byte for byte and both digests matched each manifest row. Grid, placement
and timing evidence comes from the linked studies. From the repository
root, set `d` to a directory containing the separately archived field
and disturbed recording pairs from the linked reproduction procedures.

```sh
set -e
cargo build --release --locked --offline -p orbital_bench_observation
for mode in matched verified crosscheck; do
  target/release/observation_record "$mode" "$d"
done
fixtures=packages/orbital_bench/native/observation/fixtures
for study in field matched verified disturbed cross; do
  while read -r name input output; do
    case "$study" in
      field|disturbed) mode=nadir; name=nadir-$name ;;
      *) mode=nominal ;;
    esac
    target/release/orbital_bench_observation "$mode" "$d/$name.in" > "$d/replayed"
    cmp "$d/replayed" "$d/$name.out"
    printf '%s  %s\n' "$input" "$d/$name.in" "$output" "$d/replayed" | shasum -a 256 -c -
  done < "$fixtures/$study.sha256"
done
```

[camera]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Test%20camera%20datum%20stability%20and%20joint%20outage%20coverage%20on%20a%20changing%20field%22
[rate]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Test%20independent%20rate%20evidence%20against%20common%20and%20secondary%20gyro%20steps%20before%20any%20isolation%22
[wheel]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Bound%20wheel%20fault%20detection%20and%20response%20with%20independent%20rotor%20and%20drive%20indications%22
[loads]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Register%20directional%20disturbance%20bounds%20and%20sweep%20the%20untested%20torque%20cap%20interval%22
[field]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Confirm%20the%2016%C3%9716%20nadir%20field%20choice%20against%20independent%20higher-degree%20gravity%20and%20measured%20Earth%20orientation%22
[bound]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Derive%20a%20moving%20tracking%20bound%20that%20admits%20estimated%20attitude%20knowledge%22
[combined]: https://github.com/donovanrost/orbitaldynamics/issues?q=is%3Aissue%20in%3Atitle%20%22Replay%20one%20simulated%20observation%20with%20moving%20guidance%2C%20estimated%20attitude%20and%20a%20disturbed%20plant%22
