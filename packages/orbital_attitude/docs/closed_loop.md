# Closed-loop attitude trial

The [attitude and gyro bias study](attitude_estimation.md#results-and-decision)
compares these supplied estimates with a filter driven by simulated sensors.

The [pilot review](../../../docs/feature_set/shared_rust_pilot_review.md) limits follow-up to separate simulations of estimate prediction and stopped-wheel recovery.

The [integration test](../../../crates/orbital_attitude_control/tests/closed_loop.rs) drives the
[portable step](tick_contract.md) from simulated estimates and wheel feedback.
With ideal measurements it reproduces direct tracking bit for bit on the same
test plant. **Coasting on bad feedback can delay reacquisition at wheel
capacity.** In the [paired recovery study](capacity_recovery.md), 27 of
256 nominal 65° runs failed to settle by 540 s.

This host experiment supplies estimates. It does not estimate attitude from
raw observations, qualify a flight policy or change ground propagation.

## Measurement boundary

The [simulator](../../../crates/orbital_attitude_control/tests/closed_loop/sim/mod.rs) owns truth,
sensors, delivery and actuators. Only that module and its children can inspect
plant fields. The [caller](../../../crates/orbital_attitude_control/tests/closed_loop/policy.rs)
borrows immutable configuration and receives a copyable inbox, caller time
and hold, fixed state, command storage and four staging slots. It uses only
core operations and the dependency-free controller. The controller receives
the selected attitude, body rate, axial momenta, current reference, elapsed
and hold seconds through the existing preparation API. Neither the caller
nor the controller receives a plant, a clock or a sensor callback.

A tick starts at k seconds on a continuous relative clock. Tags are unsigned
nanoseconds. Differences are checked before conversion to seconds. Each
channel delivers at most one message with a sample time (validity epoch),
arrival time, validity flag and value. The caller applies these rules.

1. Require sample ≤ arrival ≤ now. A violation suppresses this tick and
   discards the offending delivery. A regressing caller clock returns an error.
2. Cache the newest estimate and wheel sample separately. Discard and report
   earlier or duplicate samples. Age is now minus sample time, inclusive
   through 2 s. A dropped packet can leave a usable measurement, and the
   controller recomputes a command from it. Guidance must arrive for exactly
   this tick.
3. A newer invalid delivery replaces its predecessor. Require a true sender
   flag and all [sample checks](tick_contract.md#preparing-and-consuming-a-sample),
   including finite components, squared quaternion norm within 2 × 10⁻¹²
   of one and feedback within capacity. No repairs. To identify simultaneous
   faults the caller can repeat preparation with neutral values for rejected
   channels. A nonempty cause mask prevents evaluation with these values.
4. Command immediately on the first usable tick. After a fault during
   tracking, suppress until the second consecutive usable tick. A fault
   during recovery restarts the count. Suppression publishes zero torque
   for the hold, so wheels coast. Normal commands last one second except for
   the final partial hold. A terminal zero hold leaves command storage intact.
   Structural and arithmetic errors return before committing caller state
   or command.

The script checks exact transitions. For example, missing estimates at
10–11 s are bridged. A gap at 15–18 s suppresses at 17–18 s, recovers at
19 s and resumes at 20 s. Invalid data at 38 and 40 s interrupt recovery.
Separate tests cover simultaneous faults and ages of 2 s and 2 s + 1 ns
using an off-grid sample. A fixed sensor latency of 0.3 or 1.5 s delivers at
the next eligible tick, one or two ticks late. The reference stays current.
There is no prediction, jitter model or queue contention.

## Model and checks

The [frozen acquisition model](../test/fixtures/dynamics_baseline/acquisition_6.json)
has diagonal locked inertia (12, 14, 10) kg m², four tetrahedral axes,
0.2 N m s capacity, 0.04 N m rating and a speed-dependent torque curve.
The test plant rejects any nonzero off-diagonal inertia entry.
Natural frequency is 0.2 rad/s and damping ratio is one. Start at rest
2° about (1, 2, −2)/3 with momenta (0.01, −0.02, 0.03, −0.04) N m s.
Track a rotation from identity about (2, −1, 2)/3 at 0.001 rad/s for 300 s.

As in [simpleNav](https://hanspeterschaub.info/basilisk/Documentation/simulation/navigation/simpleNav/simpleNav.html),
the simulator perturbs navigation outputs. Here the errors are bounded
uniform draws from [SplitMix64](https://prng.di.unimi.it/splitmix64.c),
seed 0x510e527fade682d1 for attitude and rate and its bitwise complement
for feedback. Right multiply truth by normalized [1, δθ/2] with a 20 arcsec
half-width on each δθ component. Add up to 2 × 10⁻⁵ rad/s per body axis
and 10⁻⁴ N m s per wheel. There is no drift or bias model.

The independent [plant](../../../crates/orbital_attitude_wheel_plant/src/plant.rs)
scales limited torque by actuator gain and applies the plant rating.
Split each hold at every true capacity stop and coast that wheel thereafter.
For each constant achieved torque vector u, advance h linearly. Integrate
Jω̇ = −Au − ω × (Jω + Ah) and q̇ = q ⊗ [0, ω]/2 with four classical RK4
substeps per segment, projecting q after each. No external torque.
Ground uses a separate adaptive integrator.

The axial stop, coast and braking case agrees with quadratic angle and
linear rate within 10⁻¹² rad and rad/s. Doubling substeps changes each
ideal endpoint component by less than 10⁻¹². Ideal decisions, diagnostics,
commands and trajectory match a direct truth driver bitwise at every tick.

The [evaluator](../../../crates/orbital_attitude_control/tests/closed_loop/sim/score.rs) requires
inertial R(q)(Jω + Ah) drift ≤ 10⁻¹⁰ N m s, squared norm defect ≤ 10⁻¹²,
no capacity excess, and per-hold Δh matching achieved impulse to 10⁻¹⁵ N m s.
Inertial momentum provides an independent physics check. For consistency
it also checks applied reaction plus Au and the reaction change plus A times
the achieved-minus-limited torque within 10⁻¹⁵ N m per segment. Unchanged
torques require identical reaction bits. Worst observed momentum drift
was 4.90 × 10⁻¹² N m s including the stress case.

## Tracking evidence

From 120 s through the terminal observation, score the sign-independent
angle of reference conjugate times truth using twice atan2 of vector norm
and absolute scalar. The table gives maxima in degrees. Delayed rows show
the maximum absolute **deviation from the expected lead**, 0.057296° per
tick. The controller drives a past attitude toward today's reference.

| Case | Clean | Noisy | Clean limit | Noisy limit |
| --- | ---: | ---: | ---: | ---: |
| Ideal delivery | 0.00000270 | 0.006435 | 0.001 | 0.05 |
| One tick late | 0.00000035 | 0.004607 | 0.001 | 0.05 |
| Two ticks late | 0.00002799 | 0.006689 | 0.001 | 0.05 |
| Gain 0.8 | 0.001707 | 0.005306 | 0.02 | 0.05 |
| Gain 1.2 | 0.001139 | 0.007327 | 0.02 | 0.05 |

Noisy zero-delay RMS was 0.002987° against 0.02°. All ten cases retained
at least 0.11187 N m s margin against 0.1 required, without momentum clips.
The startup fault script ends before scoring begins. It and the two moderate
slews met the noisy limits from 120 s onward.

### Outages during settled tracking

Drop estimates starting at 180 s. The caller uses the 179 s estimate twice,
suppresses from 182 s, then coasts through the first good tick. Coast peak
includes the state at command resumption. Return time measures the first
sample back at or below the 120–179 s peak (0.004484° for this seed).

| Noisy gap | Resume | Coast peak | Settled peak / RMS | Return after resume |
| --- | ---: | ---: | ---: | ---: |
| 6 s | 187 s | 0.041980° | 0.048822° / 0.011286° | 19 s |
| 10 s | 191 s | 0.071347° | 0.075897° / 0.018087° | 21 s |

Both recovered within 120 s. The 10 s negative control **exceeded the
0.05° continuous pointing limit**. Without noise its coast peak was still
0.067218°. The reference advances while the estimate is frozen. The two
commands before suppression accelerate the body along the slew axis.
At 182 s the clean error was 0.005728° and the excess axial rate was about
0.00012 rad/s. Maintaining that excess for nine seconds alone adds about
0.062°, accounting for most of the drift. This shares the delayed tracking
lead's cause. The caller never propagates the estimate to the current tick.
Reusing it keeps commands available but introduces an apparent lag of about
reference speed times sample age, leaving excess rate when commands stop.
The [paired outage study](outage_prediction.md) compares prediction and
freshness windows across seeds and placements.

These observations apply to one
seed and outage placement. Feedforward hold, rate damping and retaining the
last command remain unevaluated policy alternatives for integration review.

### Saturation

| Initial offset | Plant rating (N m) | Rating / curve / momentum clips | Stops by wheel | Excess feedback ticks |
| --- | --- | --- | --- | ---: |
| 20° | No extra cap | 11 / 13 / 2 | 0, 0, 1, 1 | 5 |
| 20° | 0.025 | 11 / 15 / 1 | 0, 0, 0, 1 | 1 |
| 65° | No extra cap | 69 / 57 / 14 | 3, 0, 4, 4 | 240 |

Stops count nonzero achieved demands ending at capacity. Both 20° cases
settled below 0.00644° peak. The 65° negative stress control reached
177.92° peak over 120–300 s. Physics, suppression causes and replay
remain checked throughout. In the [paired recovery study](capacity_recovery.md)
this seed settled at 529 s. At nominal noise 255/256 runs recovered at
20° and 229/256 at 65° under the extended criterion. Several parked
wheels can repeatedly interrupt the two good samples needed to resume.

## Replay and reproduction

From the repository root with Rust 1.91 or later, run

```sh
cargo test --locked --offline --test closed_loop -- --nocapture --test-threads 1
cargo test --locked --offline --release --test closed_loop timing -- --ignored --nocapture
# Intentional regeneration only
WRITE_CLOSED_LOOP=1 cargo test --locked --offline --test closed_loop mixed_capture
```

[Replay](../../../crates/orbital_attitude_control/tests/closed_loop/replay.rs) starts with the same
immutable model and fresh caller state after the simulator returns. Each
[capture](../../../crates/orbital_attitude_control/tests/data/closed_loop.txt) line holds hexadecimal
words for now, hold, estimate, feedback and reference, followed by expected
outputs. Messages have a presence word and, when present, sample, arrival,
validity and binary64 payload bits. Output words cover mode, cause and discard
masks, body command and prediction, wheel requests, limits, clips and optional
observation including tracking diagnostics. The frozen 81 observations include
startup, faults, clips, a half-second hold and terminal observation. Replay
requires no plant or noise generation. Mutating a rate or mode verifies the
first divergent tick, field and words. Exact comparison assumes the same
floating-point profile. Regenerating simulated truth across math libraries
may change bits.

## Host cost

Original trial before the prediction study. Apple M1 Pro, Rust 1.100.0,
release profile. One warm-up then seven alternating runs, median
ns/sample (range). The
[benchmark](../../../crates/orbital_attitude_control/tests/closed_loop/sim/bench.rs) excludes
scoring and capture. Isolated loops use 500,000 samples each.

| Work | Direct | Ideal messages | Noisy messages |
| --- | ---: | ---: | ---: |
| Day, 86,400 holds | 391.01 (390–391) | 433.04 (432–435) | 448.55 (448–451) |
| 1,024 seeded 300 s slews | 386.05 (386–396) | 427.47 (426–433) | 442.50 (442–443) |
| Sensors and delivery | — | 19.40 (19.29–19.53) | 28.09 (27.99–28.29) |

Active policy cost 136.18 (135.75–136.46) versus 121.28 (121.02–121.60)
direct, a 14.90 ns difference. Suppression took 23.81 (23.75–23.94).
An earlier 20.91 ns difference exceeded the 15 ns investigation threshold.
An inline hint reduced it to 13.94 ns in that comparison, partly because
direct timing also shifted. The difference depends on the build.

Full ideal/direct ratios were 1.107 and 1.107 on this test plant, noisy/direct
1.147 and 1.146. Ideal overheads of 42.03 and 41.42 ns were below the
predeclared 86 ns comparison allowance (about 10% of a ground kernel sample).
These are host measurements with different physics and workload from the
[ground baseline](dynamics_baseline.md#candidate-verdict). The release NIF
hash, scientific digests and input and output sizes matched before and after
across four local batches each of W1–W4. No target timing or flight
suitability follows.

### Caller cost after adding the outage study

On the same host and toolchain, repeat the timing command in original,
expanded, expanded, original order. Each entry below gives two seven-run
medians in ns/sample for the existing mixed benchmark.

| Build | Direct | Active reuse | Suppressed |
| --- | ---: | ---: | ---: |
| Original | 120.20 / 120.35 | 135.42 / 135.73 | 23.64 / 23.65 |
| Expanded | 119.19 / 119.46 | 141.99 / 142.03 | 31.01 / 31.11 |

Active reuse rose about 6.5 ns. Its direct comparison exceeded the 15 ns
investigation threshold. Keeping policy and window outside mutable state,
skipping age calculation on reuse and trying forced inlining did not
restore the original timing. Suppression slowed too, even though it never
predicts. The extra paths changed the compiled caller. We have not isolated
a single instruction responsible. Retain ordinary inline hints. Expanded
ideal day and acquisition overheads stayed below 49 ns per sample, within
86 ns. The [prediction benchmark](outage_prediction.md#cost-and-contract)
uses a separate loop with a moving estimate and compares policies within
that loop. These changes affect only the host harness.
