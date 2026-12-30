# Portable attitude sample contract

See the [pilot review](../../../docs/feature_set/shared_rust_pilot_review.md) for the limits of bitwise agreement across callers.

The [control crate](../../../crates/orbital_attitude_control/src/lib.rs) validates a configuration and
evaluates one sample without a simulator. The [host simulator](../../../crates/orbital_attitude_simulation/src/control.rs)
validates the model once per plan and borrows each decoded torque curve.
It obtains each reference row by value from the adapter or a typed slice, advances simulated feedback and
calls the same step within a single dirty-CPU propagation call. The simulator
reuses its buffers without requesting envelope traces. Passive runs initialize
stored momentum and extrema once and skip the step. The [baseline](dynamics_baseline.md)
remains the comparison standard. The [target trial](target_trial.md) exercises two emulated profiles.
Hardware timing and flight suitability remain unproven.

## Conventions

See the [shared arithmetic decision](../../../docs/rust_math_conventions.md) for the raw and validated rotation boundaries.

Rust callers import `Reference`, `RadPerSec`, `RadPerSec2`, `Quaternion`
and `Vector3` from `orbital_foundation_rotation`. Use `Transition::reference_at`
for a planned slew or `orbital_attitude_control::decode_reference` for a row.
The planner's `at_epoch` sample uses degrees and cannot enter `Demand::Track`.
Construct estimates and references with raw quaternions. Preparation checks
both before evaluation. Keep wheel momentum and torque in configuration order
and packed reference rows as ten scalar words.

Use binary64 SI quantities, radians and a single inertial frame throughout a run.
Ground uses Earth J2000 or GCRF. An active Hamilton quaternion in scalar-first
order [w, x, y, z] maps body to inertial by q ⊗ (0, v) ⊗ q*. Both attitudes and
prepared body wheel axes must have squared norm within 2 × 10⁻¹² of one.
Validation preserves the supplied signs and components.

| Value | Meaning |
| --- | --- |
| Estimate | Body attitude and angular velocity relative to inertial in body axes, rad/s |
| ReferenceRow | Four attitude components followed by three spatial rate and three spatial acceleration components in inertial axes, rad/s and rad/s² |
| Feedback | Relative axial momentum h in N m s, in configuration order |
| Open-loop demand | Requested rotor torque u = dh/dt in N m, in that same order |
| Interval | Seconds since the previous sample and seconds to hold the new command |
| Held | Requested body torque, predicted body reaction, requested and limited rotor torques in N m, clip flags and optional trace |

Elixir converts profile degrees to radians before packing guidance.
The host simulator converts diagnostic errors back to degrees. It supplies
plant attitude and body rates as an ideal-knowledge stand-in to the controller. The caller aligns samples, frame and epoch scale before preparation.
Ground epochs use seconds from J2000 in one scale, with UTC runs split at leap
seconds. Durations and reference derivatives share that continuous time basis.
The interface reads no clock and applies no timestamp freshness policy.
The [closed-loop trial](closed_loop.md) shows a caller that checks delivery
times, coasts on bad inputs and replays captured messages without a plant.

## Setup

The [vehicle library](../../../crates/orbital_attitude_vehicle/src/lib.rs) supplies
the borrowed locked inertia and ordered wheel hardware. Pass a separate
`Allocation` in the same order to `Spec` and the simulation `Model`. A missing
or extra row fails at the allocation stage at the first unmatched index.
The controller retains the supplied rows and never rebuilds them during a tick.

`Config::new` borrows the wheel array and each curve. Prepare these views once
when decoding a model. All numbers must be finite. The locked body inertia in
kg m² is already symmetrized, exactly symmetric and positive definite. As in
[Motion.Inertia](../lib/orbital/attitude/motion/inertia.ex), divide by the largest
diagonal and require every principal minor of the second moment matrix
½ tr(J) I − J to be at least −10⁻¹². This permits planar bodies.

The nominal period T must be positive and normal. Optional tracking gains are
positive natural frequency ωn in rad/s and positive damping ratio ζ. Require
ωn T < min(4ζ, 1/ζ) at setup. Tracking needs gains and at least three wheels.
Open loop needs at least one wheel. Passive simulations skip controller samples.

Each wheel has positive rating and momentum capacity, and nonnegative rotor
inertia in kg m². Zero inertia denotes missing speed information. A nonempty
curve requires positive inertia and at least two points from zero speed through
capacity (last speed times inertia ≥ capacity × (1 − 10⁻¹⁴)). Speeds increase
strictly and motoring torques are nonnegative and nonincreasing. A curve may
exceed the separate rating.

Let A have the ordered body axes as columns. For fewer than three wheels require
zero allocation rows. Otherwise validate rank and the Frobenius condition of
A Aᵀ (limit 10¹⁰, tested squared with four epsilons of rounding slack). Compare
each supplied component against the [ground construction](../lib/orbital/attitude/motion/allocation.ex)
within 2 × 10⁻¹² max(1, |expected|). This uses the orthogonal shortcut or direct
inverse for three axes and Aᵀ(A Aᵀ)⁻¹ for redundant arrays. Recomputing once
avoids a fixed identity residual threshold near the conditioning limit. Keep the
original rows for reproducibility.

`Capacity` bounds wheel count and points **per wheel** independently. Setup scans
the wheels and curve points. Preparation is linear in wheel count with constant
auxiliary storage. A target caller chooses limits to fit its own storage and
timing budget. Ground permits 64 wheels with no fixed curve length limit, one
million intervals per grid and 512,000,000 history bytes. The simulator and Elixir enforce grid bounds.
The adapter enforces the packed history limit. The portable crate has no allocator, threads, hardware access,
global mutable state or dependency on execution topology. OTP owns distribution.

## Preparing and consuming a sample

1. Advance simulated momentum in the plant using the preceding limited torque
   and elapsed time, clamping h + u Δt to ±capacity. Supply this explicitly for
   truth-fed simulation or pass independent measurements. The controller never
   advances feedback. Stored momentum is A h. Predicted body reaction is −A u
   for limited rotor torques, distinct from measured response.
2. Call `prepare` with the estimate, demand, feedback, interval and caller-owned
   storage. All wheel slices including any trace must exactly match the wheel
   count. Initial storage contents are opaque. Reject non-finite inputs, invalid
   attitudes, unsupported demands and |h| above capacity. Forcing excess momentum
   back inside capacity in a short hold could exceed the rating. Recovery from
   sensor errors is a separate policy.
3. Call `Prepared::evaluate(&mut stage)` with exactly one reusable
   `Staged::default()` slot per wheel, including for a terminal sample.
   A successful positive hold replaces all of `Held`. Scratch is unspecified
   on failure. The observation and held data contain no references to scratch.
4. Read the returned `Observation`. For tracking, choose the sign of q* ⊗ qref
   that makes the first nonzero component positive. Record negation, exact
   scalar-zero tie, signed vector e, absolute scalar and body rate error Δω
   (estimate minus reference rotated into current body axes). The caller computes
   angle 2 atan2(‖e‖, |scalar|) and rate error ‖Δω‖. At a terminal sample refresh
   these diagnostics and stored momentum while retaining the previous hold.
5. For each commanded hold, increment each set rating, envelope and momentum
   flag's count by one and duration by the actual hold, in sample order.
   Causes may overlap. Accumulate peak absolute limited torque and feedback
   magnitude separately. An enabled trace records reach speed and envelope bound
   when the motoring curve was evaluated. Terminal observations contribute no
   clip increments even if the retained flags are set.

Elapsed time is finite and nonnegative, normally zero at startup. It need not
equal T or the previous hold and is unused by the present law. Hold time is
finite from zero through T + 4 × 10⁶ ε T, with ε = 2⁻⁵². On the ground grid,
each rounded endpoint i T loses at most 10⁶ ε T for i ≤ 10⁶. Rounding duration/T
to an integer can cost another 10⁶ ε T at the last endpoint. The fourth term
covers subtraction and rounding slack. Both signed zeros mean observe only.
Every positive hold, including a subnormal final interval, commands. With
|h| ≤ cap, the two numerators −cap − h and cap − h straddle zero. Division by a
positive finite hold cannot produce NaN. Overflow only widens the limiting
interval to infinity.

## Evaluation and failure behavior

For measured body rate ω, transform the reference spatial derivatives into
current body axes as w and α. With the signed vector e above, request

    τ = J (α − ω × w + 2 ωn² e − 2 ωn ζ Δω) + ω × (Jω + A h)

Compute each rotor request as the negative dot product of its allocation
row with τ. Open loop supplies rotor requests directly and reports their
negative axis-weighted sum as the body command. Apply the rating first.
For rated torque u, compute motoring reach as min(cap, h sign(u) + |u| hold).
Preserve the sign of zero. Positive reach with a curve uses linear interpolation
at reach divided by rotor inertia, even when the hold starts by braking.
Finally constrain torque to [(−cap − h)/hold, (cap − h)/hold].

Work is linear in wheel count plus a binary search for each active curve.
Preparation sums stored momentum in the feedback validation pass.
Evaluation checks the sum before using it and stages each request, limit, clip set and optional envelope once.
After checking the reaction it commits to equal-length buffers without
further fallible arithmetic. All errors preserve the previous command, flags
and trace bit for bit. A terminal call skips command arithmetic entirely.

| Evaluation error | Cause |
| --- | --- |
| StageLength | Scratch length differs from wheel count |
| StoredMomentum, TrackingRate | Nonfinite stored sum or rate error, including on a terminal call |
| Command, OpenLoopCommand, Reaction | Nonfinite requested or predicted body vector |
| Request(i) | Nonfinite allocation result before limiting |
| MomentumRange(i) | Overflow in a momentum numerator before division |
| EnvelopeSpeed(i) | Nonfinite reach speed, even if tracing is disabled |

A reach overflow saturates safely because the numerator check excludes
overflow of cap + |h|. Even an overflowing product followed by braking
reaches capacity. A momentum quotient may overflow outwards as described
above. Neither infinity is published. The ground adapter returns
`:numerical_range` for arithmetic failures, invalid plant attitude or body
rate, and nonfinite feedback. This includes overflowing allocation requests
that clipping could previously hide with diagnostics off. Invalid elapsed or
hold intervals return `:invalid_grid`. Configuration, lengths, malformed
references, unsupported or invalid demands and over-capacity feedback return
`:invalid_input`. The nominal active period must be normal even though a final
hold may be subnormal. Existing Elixir validation still runs first.

The memoryless sign choice can switch under noise near a half turn. See
Mayhew, Sanfelice and Teel, [Quaternion-Based Hybrid Control for Robust
Global Attitude Tracking](https://hybrid.soe.ucsc.edu/sites/default/files/preprints/50.pdf),
IEEE Transactions on Automatic Control (2011), for a hybrid approach.
Independent clipping can change the body torque direction. For array geometry
see Markley, Reynolds, Liu and Lebsock, [Maximum Torque and Momentum Envelopes
for Reaction Wheel Arrays](https://ntrs.nasa.gov/citations/20110015369),
NASA Technical Reports Server, preprint 20110015369.

## Standalone evidence

[Replay](../../../crates/orbital_attitude_control/tests/replay.rs) reads the original short JSON
fixtures directly. It compares 51 samples in 15 active cases, skips three
passive cases and checks both unstable gain configurations. A separate
[301-row tape](../../../crates/orbital_attitude_control/tests/data/acquisition_6.txt) adds the seeded
case with the most wheel-holds having multiple clip causes. Its original
fixture has no history. The tape stores time, attitude, body rate, momentum,
command, reaction, requests, applied torques, angle and rate errors, then
the reference row. Model and summary still come from the frozen JSON.
To regenerate on the pinned build, run from the attitude package

```sh
ATTITUDE_EXACT=1 MIX_ENV=test mix run dev/control_tape.exs
```

The generator checks count, final state and summary for all 16 acquisitions
before writing. Replay checks torque bits, terminal retention, independent
per-hold clip decisions, exact totals and the baseline diagnostic tolerances.
Other acquisitions and ground-only errors remain covered by ExUnit.
[Analytic tests](../../../crates/orbital_attitude_control/tests/contract/evaluation.rs) also exercise
moving references, axial motion, allocation, clipping and arithmetic failures.

## Independent builds

From the repository root with Rust 1.91 or later, run

```sh
cargo tree --locked --offline
cargo build --release --locked --offline
cargo test --locked --offline
cargo test --release --locked --offline
cargo test --locked --offline --test replay
cargo test --locked --offline --test allocation
```

The standalone rlib uses `no_std`, forbids unsafe code and has no features,
registry dependencies or runtime dependencies. Only controller tests depend
on the wheel plant. It has no build script, alloc or std imports, or mutable statics.
The host-only [allocation test](../../../crates/orbital_attitude_control/tests/allocation.rs) counts
allocator calls across 5,024 attempts. It loads the half turn, acquisition
and reversal before counting, then exercises commands, terminal observations,
input rejection and arithmetic failure for 16 repetitions. It runs without the parallel test harness.
See [timing results](dynamics_baseline.md#isolated-controller-cost).

Basic operations use [Rust floating-point semantics](https://rust-lang.github.io/rfcs/3514-float-semantics.html).
Bit comparisons require round-to-nearest ties-to-even, gradual underflow,
unchanged operation order and separate rounding of products and sums. Avoid
fast math and fused substitutions. The ground command and limiting formulas
need basic arithmetic, comparisons and sign operations. Square roots and atan2
for diagnostics stay with the caller. No target libm is selected. The target release probes reject linked panic
paths. Open-loop requests and adjacent curve points use checked access.
Dynamic torque bounds use ordered comparisons after validation, preserving
the input on ties. See the [image audit](target_trial.md#static-target-evidence)
for compiler helpers and the limits of this evidence.

The [root workspace](../../../docs/rust.md) now owns standalone control builds,
tests and the lockfile. Two independent callers exercise the same crate.
Dynamics keeps its own lock, thin LTO and single codegen unit. The Thumb
harness retains its target-only release profile and lock. In the attitude
package, `mix clean` removes the dynamics Cargo output and `mix compile`
uses the [build helper](../../../tools/build_rust_nif) to install changed bytes.
Separate targets preserve clean ownership with comparable warm build costs.

From the root, `tools/test --jobs 1 attitude` includes the portable tests.
Use `tools/test --dry-run` to inspect affected consumers. Rust CI also runs
independently of Mix. See [migration evidence and rollback](../../../docs/rust.md#migration-evidence-and-rollback)
for the exact checks and how to restore the previous workspace layout.
