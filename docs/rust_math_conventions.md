# Portable vectors and attitude rotations

**Arithmetic contract.** Use three distinct, fixed-size types in a small
portable foundation library. Share the arithmetic below where the operation order
matches. Callers retain their frame, validation, sign and failure policies.
The [portable library](../crates/orbital_foundation_rotation/src/lib.rs) implements
this contract. The historical cost tables below describe array-based sources
at `a505d453a`.

See the [foundation review](rust_foundations.md) for the limits of reuse beyond rotations.

## Reading a rotation

Use binary64 Cartesian components and active scalar-first Hamilton quaternions
`[w,x,y,z]`. Write the left operand as `[a,b,c,d]`. Evaluate each line left to
right with separate multiplications and additions, without reassociation or FMA.

```text
a*w - b*x - c*y - d*z
a*x + b*w + c*z - d*y
a*y - b*z + c*w + d*x
a*z + b*y - c*x + d*w
```

For unit operands the right factor acts first. The
[NAIF basis products and composition rule](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/cspice/qxq_c.html)
give i j = k. Check the cross-term sign as well as storage order when porting
scalar-last, flipped products such as those in Markley and Crassidis,
*Fundamentals of Spacecraft Attitude Determination and Control* (2014).
[Sommer et al.](https://arxiv.org/abs/1801.07478) explain the convention conflict.

In the [attitude contract](../packages/orbital_attitude/docs/tick_contract.md),
q maps body to inertial. Positive 90° about Z sends X to Y. For a unit q,
the spatial vector is the vector part of q (0,v) q*. Conjugation negates x,y,z.
Use the **cross form** in control and simulation. Set u = [x,y,z], c = u × v,
then compute `v + (c*w + u×c)*2`. A sandwich with two products rounds differently
and scales by the squared norm on raw inputs. Keep those algorithms distinct.
The inverse direction uses the conjugate of the checked rotation.

Keep the right-handed cross components in cyclic order, beginning with
`a[1]*b[2] - a[2]*b[1]`. Dot adds component products from index zero upward.
The Rust 1.91 f64 iterator sum starts at negative zero, preserving the sign
of an all-negative-zero sum like the explicit three-term expression on this
profile. Retain existing reductions, including the estimator's generic dot
and accumulator seeds. This observation gives no license to reorder sums.

## Shared interface and ownership

The compiler rejects swapping `Plant.q` and `Plant.h`. Transparent wrappers
keep array storage. Use copyable values and explicit array conversion
at boundaries. Transparency of a field gives no wire guarantee for its parent.

| Type | Operations |
| --- | --- |
| `#[repr(transparent)] pub struct Vector3(pub [f64; 3])` | ZERO, Add, Sub, scale(f64), dot, cross, rotation_term(w, v) |
| `#[repr(transparent)] pub struct Quaternion(pub [f64; 4])` | Component access, product(rhs) → Quaternion, conjugate, leading_negative() → bool, normalize_with(sqrt) → (Quaternion, f64) |
| `#[repr(transparent)] pub struct UnitQuaternion(Quaternion)` | Private field, checked(Quaternion) → Option<Self>, conjugate → Self, rotate(Vector3) → Vector3, quaternion() → Quaternion by value |

The rotation library also owns `Reference` and the transparent `RadPerSec`
and `RadPerSec2` vectors. Slew owns `DegPerSec` and `DegPerSec2`. Explicit
constructors separate units and derivative order without changing arithmetic.
Only `Transition::reference_at` converts a planned sample for control. It
multiplies each spatial component by π/180 after the checked degree lookup.

- `u.rotation_term(w, v)` computes the polynomial `(c*w + u×c)*2` above.
  It has no unit assumption. Only the checked type has a public rotation
  method. Control adds the term to v using the immutable estimate already
  checked by prepare. This avoids storing a second quaternion or repeating
  validation in evaluate. Simulation uses the same arithmetic after stage
  projection. A second check could change the first error, for example by
  rejecting a stage before orbit or solar geometry is examined. Even finite
  components can overflow the squared norm and divide down to zeros.
  Preserve raw stage exceptions and the existing solver and output checks.
- Check finite components and **|Σq² − 1| ≤ 2 × 10⁻¹²**, preserving every bit.
  No tolerance argument, unchecked constructor or mutable component view.
  Keep stricter domain checks. Two admitted operands with defects near the
  upper limit can produce a defect near 4 × 10⁻¹² in one multiplication.
  Multiply raw values and check again at a rotation boundary.
- `normalize_with` computes n = sqrt(Σq²) once, divides each component by n
  and returns the raw result and n. Keep division, including exceptional
  results, and let callers compute |n − 1| where needed. No implicit projection
  or fallback identity. Rust 1.91 core lacks f64 sqrt. Accept a callable so the
  plant closure, estimator and navigation traits and host sqrt retain their
  owners. No common math backend is required.
- `leading_negative` tests the first nonzero component in storage order for
  negativity, returning false for all signed zeros. Apply to finite values.
  Keep error flags, time, units, frames, matrices, from-axes algorithms,
  exponential maps and interpolation local. Try inline hints for tiny hot
  operations and measure them in the consuming profiles.

Use `crates/orbital_foundation_rotation`, edition 2024, Rust 1.91, unconditional
`no_std`, no allocation, build script, features or dependencies. The
[foundation layer](../packages/orbital_foundation/layers.exs) already owns math
and [Quaternion](../packages/orbital_foundation/lib/orbital/foundation/quaternion.ex).
[Package reachability](../packages.exs) includes attitude and estimation through
astro or CCSDS to foundation. Bench is development-only with `:any`.
The [attitude layer](../packages/orbital_attitude/layers.exs) sits below dynamics.
An attitude owner would require an upward dependency for an astro user.
Add no Mix edge. Keep existing floors, including Rust 1.86 for orientation.

Use normal path edges from control, wheel plant, host simulation,
the observation harness and the dynamics adapter for matching pointing math.
Keep the control → plant edge dev-only. Register the portable member, edge kinds,
external inputs, affected-selection tests and consumer trees under the
[Cargo audit](rust.md#selection-and-expansion). Update workspace, adapter,
target and example locks as applicable. Exercise a downstream Cargo caller
passing the same values through all three attitude libraries. Keep Rustler in
the on-demand package adapter. No host dependency may reach portable code.

### Compile-time checks

Run external rustdoc `compile_fail` examples with compiling twins. Bind the
valid and invalid values in the same prelude and switch one identifier or
field access. Check failures individually for the intended reason. Keep the
plant example in the plant crate to avoid a reverse dependency.

| Reject | Compiling control |
| --- | --- |
| `take_quaternion(wheels)` | `take_quaternion(raw)` |
| `take_rotation(raw)` | `take_rotation(unit)` |
| `unit.0` outside the library | `raw.0` |
| `raw.rotate(v)` | `unit.rotate(v)` |
| `Plant { q: wheels, ..p }` | `Plant { q: raw, ..p }` |
| `unit.0[0] = 0.` | `raw.0[0] = 0.` with both bindings mutable |
| Raw vector or angular acceleration as a rate | `RadPerSec::new(v)` or `RadPerSec::ZERO` |
| Private tuple constructor or field access | `RadPerSec::new(v)` and `rate.vector()` |
| Degree rate or acceleration in the radian field | Corresponding radian wrapper |
| Degree sample as a reference or tracking input | `reference_at` result, borrowed for tracking |

## Consumer map

Paths below are relative to the linked source directories. Preserve these
boundaries even when the implementation of a primitive moves.

### Production attitude code

| Site | Matching arithmetic | Local meaning and policy |
| --- | --- | --- |
| [Control](../crates/orbital_attitude_control/src/) `lib.rs`, `config.rs` | Vector and quaternion values, axis dot, cross, squared norms | Keep raw Estimate and Reference until prepare. ReferenceRow stays ten doubles, q then inertial spatial rate and acceleration in rad/s and rad/s². Body rates are body-relative-to-inertial in body axes, rad/s. Config borrows the [vehicle](../crates/orbital_attitude_vehicle/src/lib.rs) and separate allocation rows. Shared checks retain squared axis tolerance, locked inertia in kg m², conditioning and row order. Axis(i), EstimateAttitude and ReferenceAttitude remain distinct. |
| Control `evaluate.rs` | Add, subtract, scale, cross, dot, conjugate, Hamilton product, cross-form rotations | Rotate both spatial derivatives into current body axes. Error is estimate* × reference in quaternion order. Choose the first nonzero component positive. Report negated, half_turn for either scalar zero, absolute scalar and signed vector. Keep rate subtraction, finite errors, torque ordering, staged publication and terminal observation. Reuse validation without growing Prepared. |
| Control `estimator.rs`, `estimator/math.rs` | Checked measurement, leading sign, product and division | Fuse rejects malformed norms before age checks and canonicalizes admitted measurements. Innovation uses conjugate(prior) times measurement and flips twice the vector only for scalar < 0. At zero the vector can stay negative. Right injection uses a one-second step, squared angle ≤ 0.0625, local series and Sqrt. Preserve gating, covariance, replay, restart and numerical failure. |
| [Wheel plant](../crates/orbital_attitude_wheel_plant/src/plant.rs) | Raw product, gyro cross, normalized components | Vector3 and Quaternion wrap arrays. Wheels is four ordered scalars, h in N m s or torques in N m, never spatial. Project axes in wheel order. RK4 uses q × (0,ω) then scales by ½, passes raw stages to load and projects after each substep. Finite in-range initial state is a caller precondition. |
| [Simulation](../crates/orbital_attitude_simulation/src/) `math.rs`, `plan.rs` | Shared vector operations, conjugate, product, cross rotation and division | Keep M as three rows, slice decoding local. Initial attitude uses the inclusive squared check, invalid input on failure. Plate normals use absolute **norm** error ≤ 10⁻¹⁰. Keep trajectory for `forces.rs` solar geometry. Its reexported orientation matrix rotate is separate from simulation's quaternion rotate. |
| Simulation `simulation.rs`, `step.rs`, `forces.rs`, `control.rs` | Same primitives | Dormand–Prince uses raw q for derivatives. Normalize for external stage torque and inertial impulse, skip both rotations on the unforced path. Project accepted steps and dense samples, retain pre-projection defect and derivative rescaling. Keep typed numerical failures, never unwrap invalid rotations. Reject nonincreasing epochs, consecutive signed dot < 10⁻¹² or interval times max endpoint speed ≥ π. Preserve output signs. Spatial rates and tracking diagnostics use degrees/s and degrees. Angle is 2 atan2(norm(vector), absolute scalar). |
| [Dynamics](../packages/orbital_attitude/native/dynamics/src/) `math.rs`, `pointing.rs`, `lib.rs` | Local V, Q, vector helpers, product and division | resolve projects directions, rejects singular roll below 10⁻⁸, converts axes via trace/diagonal branches with division, normalizes again after right mounting and returns degree derivatives. Keep tuple conversions and native-endian binary rows. Bad setup/reference maps to invalid_input, invalid propagated estimate to numerical_range, grid and ambiguity errors stay separate. |

The Elixir constructor bounds components to ±10¹⁵, rejects norm below 10⁻¹²
and normalizes, including after multiply. Its rotation vector flips only for
negative scalar. Ground converts degree guidance to radians before packing.
Keep one continuous run scale and one inertial frame, e.g. Earth J2000 or GCRF.
Orbit inputs in km and km/s stay at the geometry boundary, with relative air
velocity converted to m/s. Retain one dirty CPU call per propagation and
[Elixir/OTP placement, identity, retries and resume](feature_set/shared_rust_and_flight.md#distributed-execution-contract).
Existing ideal-knowledge tracking is a simulation assumption. Preserve labeled
estimates in observation replay and keep truth confined to plant and scoring.

### Other consumers and independent references

- In [observation](../packages/orbital_bench/native/observation/src/),
  `guidance.rs` adapts array inputs for shared add, scale, dot, cross and Hamilton product. A
  spatial phase increment multiplies on the left. Nadir axes multiply the
  mount on the right. Keep the ≤ 10⁻¹² squared defect check, phase join
  limits (5 × 10⁻¹¹ relative vector norm and 10⁻¹² rate difference),
  orbital singularity checks and local trig. Its axes branches normalize
  numerators by multiplying by a reciprocal, unlike pointing's divisions.
  `moving.rs` uses the sandwich and 2‖vector‖/|scalar| for distance. Keep both.
- `verification.rs` accepts squared defect **< 10⁻¹⁰**, conjugates and
  flips principal signs only for w < 0. Keep these values raw. This file,
  `crosscheck.rs` (Reading is an attitude), `candidate.rs` (correction),
  `record.rs` (noise), `study.rs` and `experiment/verified.rs` use shared
  arithmetic directly or through helpers. Their measurement comparisons
  are **not independent quaternion references**. Keep wheel feedback,
  impulse, requests and gains in `lib.rs`, `monitor.rs`, `tracking.rs`,
  `experiment.rs`, `study/score.rs` and `tests/guidance/policy.rs` as ordered
  arrays. In `experiment/score.rs`, `nadir/score.rs` and
  `nadir/envelope/moving_field/disturbed.rs` and its `check.rs` and
  `environment.rs`, distinguish attitude, bias perturbations and stage
  rotations from ordered wheel loads and history. Keep scoring local.
- In [closed-loop tests](../crates/orbital_attitude_control/tests/closed_loop/sim/),
  `plant.rs` wraps raw normalization and product but constructs analytic axis turns.
  `mod.rs` synthesizes sensor noise, `study.rs` tests left/right prediction,
  `determination/{mod,checks,consistency}.rs` synthesize errors or evaluate
  residuals, and `score.rs` uses conjugation, sign-free angle and sandwich
  momentum. They use shared products. Capacity's allocation identity
  and scalar iterator products are separate. Retain analytic axial stop
  and coast, conservation and [ground torque checks](../packages/orbital_attitude/test/dynamics_oracle_test.exs).
- Keep the [guidance oracle](../packages/orbital_bench/native/observation/tests/guidance/oracle.rs)
  (cyclic indices, sandwich and Kepler reference), [axis jets](../packages/orbital_bench/native/observation/src/axes_oracle.rs)
  (product there differentiates a cross product), integer tests below and
  frozen ground data independent. Test adapters may convert types. Never
  compute expected answers with the new library.
- [Control example](../examples/attitude_control_consumer/src/main.rs) checks
  a rated sample. [Simulation example](../examples/attitude_simulation_consumer/src/main.rs)
  passes the same attitude and body rate through control, plant and simulation,
  then checks spin and tracking. The [target](../packages/orbital_attitude/native/control_target/)
  links control at build time for fixture generation and runtime for replay.
  Generated expectations are regression checks. Separate the host generator
  from both Thumb images and retain the independent checks above.

### Deliberate exclusions

[Orientation](../crates/orbital_orientation/src/lib.rs) uses tuple intermediates,
separate sine/cosine and row-dot matrices for passive frame changes.
[Trajectory](../crates/orbital_trajectory/src/) reexports matrix rotation and
uses Cartesian arrays and km geometry. [Navigation](../crates/orbital_estimation_navigation/src/)
uses a six-component J2000 state in km and km/s, covariance factors,
`gravity.rs` axes and its own Sqrt. Preserve time inputs and host or portable
status. None needs the attitude type to do this work.

For the remaining native name and four-double matches, keep these local
under `packages/orbital_<owner>/native/<adapter>/src`.

| Files | Reason |
| --- | --- |
| events/crosslink `geometry.rs`, `station.rs` | Tuple rotation doubles the first cross before the second. Station axes produce a quaternion. Keep vector reciprocal normalization and matrix construction local. |
| mission_analysis/platform `wheels.rs`, `arrays.rs` | Prescribed wheel hold has matching cross arithmetic with separate scalar and vector inputs. Keep both tick rotations. Array steering uses axis and angle. Neither is a migrated consumer. |
| coverage/coverage `geometry.rs`, reflector/illumination `interval/screen.rs` | Local geometry cross and direction calculations. |
| sgp4/sgp4 `lib.rs`, `orbital_sgp4_model/tests/verification.rs` | Six-state transformation and four orbital angles. Preserve reference order. |
| conjunction/pc3d `rules.rs`, link/optical `gamma.rs` and `uplink.rs`, radiation/radiation `lib.rs`, platform `thermal.rs` and `thermal/dense.rs`, illumination `search.rs` | Quadrature, interpolation weights, accumulators, thermal outputs and crossing data. Four slots alone imply no rotation. |

## Frozen checks

Run from the repository root. The [basis table](../crates/orbital_attitude_control/tests/support/rotations.rs)
uses signed integer indices and doubled coordinates for ±1, ±i, ±j, ±k
and all sixteen sign choices of (½,½,½,½). It derives signed axis images
with weights 1,2,3. The [control tests](../crates/orbital_attitude_control/tests/contract.rs)
exercise public tracking and the plant. [Simulation](../crates/orbital_attitude_simulation/src/math.rs)
checks its own product, division and rotation. Compare all 576 pair products
by bits including zero signs, all 13,824 triples for exact numerical
associativity on this group only, composition, inverse and both covers.
For (0.6,0.8,0,0) compare the YZ block with the rational matrix divided by
25 and separately freeze the rounded output bits. The positive Z quarter
turn and the rational case allow two epsilons or less per component as
specified in the test.

Tracking covers each leading axis, negative zeros and orthogonal pairs.
The [estimator test](../crates/orbital_attitude_control/src/estimator.rs) uses
prior i and measurements ±1 with large measurement variance to expose
the zero-scalar choice before and after canonicalization. Walk adjacent
binary64 scalars outward from one on both sides of the squared tolerance
for axes and attitudes. Reject zero, underflow, overflow, twice identity
and nonfinite components at preparation. Raw products accept twice identity
and pure angular rate. Raw division of zero gives NaNs, a lone 10⁻²⁰⁰ or
least subnormal gives infinity and NaNs, and a lone maximum finite component
gives zeros. Test NaN class, never its payload. Retain every expected value
through migration, adapting only imports and boundary construction.

## Reproduction and baseline

Measured on an Apple M1 Pro, aarch64-apple-darwin, Rust 1.100.0, default
workspace release profile unless specified. Use the same toolchain for
both sides, check `rustc -Vv` inside the selected environment, and provision
the [target tools](../packages/orbital_attitude/docs/target_trial.md#reproduce)
and ground dependencies first. Run one workload at a time.

```sh
cargo +1.91.0 build --locked --offline
cargo +1.91.0 test --locked --offline
export RUSTUP_TOOLCHAIN=1.100.0
rustc -Vv
cargo test --release --locked --offline
cargo test --release --locked --offline -p orbital_attitude_control -p orbital_attitude_simulation \
  --test allocation --test replay --test acquisition -- --include-ignored --nocapture --test-threads=1
cargo test --release --locked --offline -p orbital_attitude_control --test closed_loop \
  -- --ignored --nocapture --test-threads=1 sim::bench::timing filter_cost
OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
GUIDANCE_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test guidance_cost
cargo build --release --locked --offline -p orbital_bench_observation
dir=$(mktemp -d)
target/release/observation_record nadir "$dir"
NADIR_INPUT="$dir/nadir-0.in" cargo test --release --locked --offline -p orbital_bench_observation --test nadir_cost
tools/check_rust_consumers
tools/check_portable_targets
tools/check_control_target
python3 packages/orbital_attitude/native/control_target/trial.py
ATTITUDE_EXACT=1 tools/test --jobs 1 --only-changed orbital_attitude -- test/dynamics_baseline_test.exs test/dynamics_oracle_test.exs
ATTITUDE_EXACT=1 tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/attitude_baseline_test.exs
tools/test --jobs 1
tools/gate --affected
```

### Throughput and storage

Medians and min–max from one process per probe. The [recorded controller](../crates/orbital_attitude_control/tests/replay.rs)
repeats whole untraced tapes including terminal samples. It times row access,
reference conversion, intervals, preparation and evaluation with reusable
storage. The [host acquisition](../crates/orbital_attitude_simulation/tests/acquisition.rs)
uses the same recorded initial state and typed references, 300 one-second
holds, no disturbances or diagnostics and a black-box node sink. It times
simulation including result storage and drop, excluding plan setup and NIF
encoding. Both discard one warm round, then measure seven.

| Workload | Samples per round | Median (range) |
| --- | ---: | ---: |
| Three-wheel tie | 500,000 | 49.65 (49.35–57.87) ns/sample |
| Four-wheel acquisition_6 | 500,262 | 94.53 (94.36–94.75) ns/sample |
| Single-wheel reversal | 500,000 | 29.06 (28.88–29.17) ns/sample |
| Host acquisition_6 | 500 runs | 170.94 (170.81–171.53) µs/run |
| Closed-loop direct, repeated delivered estimate | 500,000 | 100.91 (100.46–101.14) ns/sample |
| Filter M0 propagate / update / replay | 200,000 each | 131.08 (130.38–131.37) / 302.16 (301.20–302.68) / 453.60 (452.31–455.40) ns/packet |

The last two use the existing alternating closed-loop probes, one warm
and seven retained rounds. Observation and nadir use seven rounds of
1,000 walks after 100 warmups, 371 ticks per walk. Guidance uses five
rounds of 1,000 table walks after 100 warmups. Below are medians and ranges
of the reported round medians, in ns/tick or ns/guidance sample.

| Input | Median (range) |
| --- | ---: |
| Embedded nominal steps / paired sensors | 118.49 (118.49–118.60) / 547.62 (547.39–547.84) |
| Guidance hold / motion / nadir, 17 / 217 / 82 rows | 7.35 (7.35–7.35) / 39.94 (39.94–39.94) / 63.52 (63.52–64.02) |
| Generated nadir early / late, tapes 0 / 7 | 318.51 (318.40–319.29) / 284.37 (284.26–284.48) |

All measured host layouts align to 8 bytes. Sizes in bytes were Estimate 56,
Reference 80, Prepared 168, Held 80, Staged 48, Observation 104, Plant 88 and
Node 64. Controller and filter allocation checks recorded zero calls in
their measured regions. Simulation preparation took zero calls. Simulation
through result drop took 12 allocator calls including frees for both 300
and 3,000 three-wheel holds. Observation, guidance and moving walks recorded
zero calls. Inclusive observation, paired and moving storage sums were
6,096, 8,224 and 7,640 bytes. These sums exclude call stack and process RSS.

### Target and replay

QEMU 11.2.0, thumbv7em-none-eabihf, fat LTO, one codegen unit, panic abort.
The link-only probe isolates setup and tick. The replay has 227,017 bytes
of read-only data per profile. Values below are bytes from one build and
one replay per profile. Direct depth is the static tick call graph in both
images. Painted high water includes the replay harness.

| Profile | Probe .text | Replay .text | Direct depth | Max incremental including inbox | Total high water |
| --- | ---: | ---: | ---: | ---: | ---: |
| M7 hardware binary64 | 10,954 | 35,604 | 616 | 1,024 | 4,760 |
| M4 software binary64 | 23,114 | 49,162 | 1,000 | 1,408 | 5,204 |

Each replay reports 4,352 bytes of data, 392 held, 384 stage and 160 caller,
51 ground, 301 acquisition and 81 inbox samples plus stress cases and four
injected misses. No physical timing or worst-case guarantee follows.
The exact ground checks passed for the 51-case corpus including all 16
acquisition SHA-256s and the loopback trial. Controller replay compared
command, reaction and requested and limited torque bits. Host replay uses
tolerances for continuous fields. Use exact mode only on a matched profile.

## Migration gates and rollback

1. Compare identical prepared inputs with round-to-nearest-even, gradual
   underflow and separate operations. Require identical bits, fingerprints,
   errors, flags, counts and scientific outputs on matched builds across
   standalone, local and two-worker replay. Preserve allocator counts and
   boundary layouts. On different profiles keep discrete decisions exact
   and use the [observable floors](../packages/orbital_attitude/docs/dynamics_baseline.md#comparisons)
   plus 10⁻⁹ times reference magnitude, relative rotation ≤ 10⁻¹⁰ rad and
   both squared defects ≤ 2 × 10⁻¹². Adaptive counts and hashes are then
   diagnostic. Never mix worker builds.
2. Require zero allocation in shared math, no new calls in measured regions,
   no caller storage or stack growth and ≤ 2% probe text growth per profile.
   Retain the [target partitions](../packages/orbital_attitude/docs/target_trial.md#choices-before-measurement)
   of 32 KiB control code/constants, 8 KiB caller data and 2 KiB incremental
   stack. Report full replay sections separately.
3. Alternate fresh reference and candidate release processes on one quiet
   host with identical inputs and profiles. For isolated times apply the
   [five then ten pair rule](../packages/orbital_attitude/docs/dynamics_baseline.md#candidate-verdict)
   with ratio limit 1.05 and reference sample CV limit 2.5% across process
   medians. Above that CV rerun before deciding. If every ratio exceeds one
   and the median is 1.02–1.05, explain generated code. Use the toolchain's
   `llvm-objdump -d --demangle` on the release test binaries and dynamics
   library. Inspect prepare/evaluate, Control::sample, Plant::loaded/segment,
   step::advance and its RHS, and pointing::resolve in their enclosing
   callers if inlined. Disassembly alone gives no timing verdict.
4. Repeat the [ground workloads](../packages/orbital_attitude/docs/dynamics_baseline.md#ground-performance-reference)
   and [distributed trials](../packages/orbital_bench/dev/attitude_trial.md#reproduction).
   Keep the existing paired rule, kernel and wall ≤ 1.10, p99 and cold ≤ 1.25,
   individual and simultaneous RSS ≤ 1.10 times baseline plus 32 MiB, and
   check ETF sizes. The [earlier paired trial](../packages/orbital_attitude/docs/dynamics_baseline.md#paired-local-verdict)
   reached 4.38% kernel/wall/RSS and 6.43% latency/cold reference variation.
   The [host extraction](rust.md#host-attitude-simulation) measured a disturbed
   day at 82,867 → 83,312 µs/scenario, with cold variation 31.5% and
   acquisition kernel/wall variation 7.20%/5.95% still open. Full-history
   worker and coordinator RSS also remains open for that earlier comparison.

On a failed gate, retain the first differing input and outputs, fix and
repeat or revert the migration commits with their edges, locks, inventory,
adapters and examples. Rebuild the NIF, restart all workers on one build
and replay the frozen ground and target cases against the preserved reference.
Keep the old verified path until inconclusive gates are resolved.

## Migration measurements

On the same M1 Pro and Rust 1.100.0 release profile, the first migration
put prepare out of line in both paths of the recorded replay loop. The
caller copied the prepared value before evaluation. A borrowed predicate
around the checked constructor restored the original placement, with one
evaluation call and no prepare call in the loop. The layout remained 168
bytes. Both builds used the same input tapes.

In ten alternating fresh process pairs with equal-length executable paths
and a shared working directory, the tie passed at 49.53 → 42.80 ns/sample
with reference CV 0.41%. The two earlier series for out-of-line preparation
are retained separately.

The two probes used 10,978 and 23,170 bytes of text. The generated replay
tape was byte-identical. Direct and incremental stack peaks were unchanged.
With only type conversions the fault harness used 24 additional bytes on
both builds. Checking bad fields individually and reusing the wheel array
for skew rejection reduced painted totals to 4,624 and 5,108 bytes, including
the harness. These are emulator observations only.

### Acceptance despite reference variation

The owner accepted this migration despite the three **inconclusive** results
below. Every final pair met its cost budget, and the independent exactness
and resource checks passed. Reference CV exceeded the limits even after
the bounded comparisons. The exception applies only to these measurements.
All budgets and independent checks remain in force for future changes.

| Final series | Reference median | Candidate median | Median paired ratio | Reference CV | Verdict |
|---|---:|---:|---:|---:|---|
| `acquisition_6` | 94.403 ns | 84.367 ns | 0.89312 | 2.676% | Inconclusive |
| Reversal | 24.606 ns | 23.665 ns | 0.96086 | 8.934% | Inconclusive |
| W2 peers coordinator RSS | 341.344 MiB | 343.734 MiB | 0.92894 | 6.856% | Inconclusive |

All ten pairs for each isolated probe met 1.05, with a reference CV limit
of 2.5%. Six reversal reference processes clustered near 24.5 ns and four
near 29.1 ns. Every candidate median (23.486–23.923 ns) was below every
reference median (24.416–29.143 ns). The rank comparison (Mann–Whitney
U = 0) was post hoc and does not change the verdict.

For W2 peers the coordinator RSS budget was 1.10× reference plus 32 MiB,
with a 5% reference CV limit. Ratios subtract 32 MiB from the candidate
before division. The first series measured 331.8 → 342.8 MiB with 6.10%
reference CV and 9/10 pairs within budget. The retry measured 341.3 →
343.7 MiB with 6.86% CV and 10/10 within budget. Both workers and
simultaneous aggregate RSS passed in both series. The earlier limits on
W1 cold time, W3 acquisition kernel and wall time, and W4 full-history
worker and coordinator RSS are separate. Those metrics passed in this
comparison, W3 local after a retry.

Revisit the decision if a matched candidate median exceeds the reference
series maximum, the reference stabilizes enough to apply the CV rule, or
another host or hardware trial contradicts these results. Recheck changes
to inlining of `prepare` or the forced inline on `UnitQuaternion::checked`.
Any exactness, allocation, layout or stack regression triggers the
[rollback procedure](#migration-gates-and-rollback).
