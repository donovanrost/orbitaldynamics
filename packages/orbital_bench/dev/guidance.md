# Bounded attitude reference study

## Registered host experiment

Evaluate a synthetic ground-approved table in a private bench test. The
ground keeps planning, route search, optimization, clearance and approval.
The [recorded observation](observation.md), controller, ground kernels and
public interfaces stay unchanged. A separate decision is required before
using any output. No truth, operational authority or target claim.

Version 1 uses Earth inertial J2000, scenario nanoseconds (unsigned) from
2000-01-01 noon GPS, active Hamilton scalar-first body to inertial poses
and inertial angular velocity and acceleration in rad/s and rad/s².
The fixed body to payload mount is a 30° rotation about X. Ground
angles and derivatives convert from degrees. The tagged result carries
request time, segment and phase where applicable, and either a controller
reference or a failure without a row.

- Hold from 1 to 5 s. Ground Motion from 5 to 55 s rotates 30° about
  (1,2,−2)/3 to the pre-ramp pose, with initial waiting, acceleration,
  cruise, braking, one second settling and a terminal ramp from rest to
  the moving endpoint. Radial nadir from 55 through 75 s. Separately
  exercise an identity to +Z half turn at rest over 190 s.
- Right side owns each join. Include the final endpoint. Keep Motion's
  binary64 offsets in seconds, using the integer nanosecond difference
  from the slew start divided by 1e9. Drop empty phases. Require ordered
  contiguous positive phases (at most seven) and normalize only the final
  end within 1e−12 s (seven additions below 256 s). At load check finite
  entries, unit poses within 1e−12 in squared norm, continuity, coaxial
  rate and acceleration (transverse residual ≤ 1e−14 in SI units),
  speed ≤ 1°/s and acceleration ≤ 0.1°/s² with 1e−14 SI roundoff.
  Precompute axis and signed scalars. Left multiply the phase pose by
  the rotation through ω₀τ + ατ²/2. No interpolation or extrapolation.
- **Clarification after the first comparison.** A table ending at rest
  reports the stationary pose with zero rate and acceleration at its
  included endpoint. Phase evaluation supplies the left braking limit.
- Use synthetic recorded estimate stand-ins, never truth. Kepler elements
  a = 7200 km, e = 0.03, inclination 0.7, node 0.4, periapsis argument
  0.3 and initial mean anomaly 0.8 rad, μ = 398600.4418 km³/s².
  Nadir needs synchronous position, velocity, acceleration and jerk in
  km and seconds at every request. Hold and motion ignore orbit.
- Write R = unit(r), N = unit(r × v), T = N × R, u = v·R, b = v·T,
  q = b/|r| and p = a·N/b. Payload axes are T, −N, −R. Right multiply
  by the mount. R′ = qT and N′ = −pT give ω = pR + qN and
  α = p′R + q′N, since the transverse terms cancel. Use b′ = a·T − qu,
  q′ = (a·T − 2qu)/|r| and p′ = (j·N − p a·T − p b′)/b.
- Reject in order outside plan, outside closed ground clearance, then
  for nadir missing or invalid quality, source other than RecordedEstimate,
  expired (now > valid through), sample unequal to now (including future
  and covered stale), absent acceleration or jerk, nonfinite inputs,
  singular geometry (including b/|v| < 1e−8) and numerical failure.
  Exercise each fault including NaN and infinity in each vector and bad
  tables. Clearance applies only to the immutable plan and recorded inputs.
  Runtime detection of substitutions is outside this experiment.
- For a negative grant ending before two clear cruise ticks, put a 0.2°
  forbidden cone on the midpoint of an equatorial sweep around the planned
  axis. Verify the analytic crossing and report the interval uncovered.
  [Sampling can miss an event](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/gf.html#Search%20step%20size).
- Skip control on invalid references, record the reason and apply zero
  simulated torque. Preserve real controller errors on valid rows. Use
  labelled ideal tracking stand-ins, 5I kg m² and the observation's X, Y
  and two Z wheels sharing Z equally. Report peak body and allocated
  wheel magnitudes of Jα and Jω against 0.02 N m and 0.2 N m s per wheel.
  These diagnostics do not establish closed-loop feasibility.

## Comparisons and budgets

Compare Profile.reference_many at seconds and quarter seconds, translated
joins and ±1 µs. At nonintegral nanosecond boundaries use the exact local
phase clock for both closed limits against Motion.phase_at and bracket
with representable requests. Check independent constant hold, integrated
trapezoid from the initial pose and ramp from the pre-ramp pose, and a
separate Kepler solve with Hill rotations from elements. Use
[Hill kinematics](https://hanspeterschaub.info/basilisk/_downloads/87af13293f726db92be69efb4350e9b8/hillPoint.pdf)
h/r² and −2(u/r)h/r² along the normal. Also perturb normal acceleration
and jerk for a separate pointwise Law check. Negating stored poses must
preserve rotations and exact derivatives. Require exact statuses and
bitwise replay in repeated and shuffled walks on one build.

Use Euclidean errors, relative terms times reference norm, n = mean motion,
and rotation distance 2 atan2(vector norm, absolute scalar) of the
relative quaternion. Binary64 with host sqrt and trigonometry. The floors
allow for cancellation near rest and degree conversions.

| Comparison | Rotation rad | Rate rad/s | Acceleration rad/s² |
| --- | --- | --- | --- |
| Stored hold | identical bits | zero | zero |
| Motion law | 1e−11 | 1e−13 | 1e−15 + 1e−12 relative |
| Kepler | 1e−12 | 1e−12 n | 1e−12 n² + 1e−9 relative |
| Ground | 1e−11 | 1e−12 max(rate norm, n) | max(1e−15, 1e−12 n² + 1e−9 relative) |
| Join continuity | 1e−10 | 1e−12 | report jump |

On M1 Pro release require each of five warmed runs to have median
≤250 ns/sample per kind over 1,000 batched walks. Count zero allocator
calls for valid and invalid evaluations. Limit table to 4 KiB, tagged
result to 128 B and non-inlined step including material nested frames to
512 B by arm64 prologue inspection. Exclude fixture decoding, caller,
test apparatus and system math internals. No ground savings claim.

## Results and decision

**No-go for the recorded observation.** The host evaluator passed the
registered screens. The [navigator](../../orbital_estimation/docs/navigation_step.md)
currently supplies minute-grid position and velocity. It cannot provide
the derivative stream exercised here. This concrete per-tick derivative
requirement meets a [criterion for navigation review](../../../docs/feature_set/shared_rust_gnc_review.md#orbit-navigation).
The [study review](../../../docs/feature_set/shared_rust_gnc_study_review.md#orbit-navigation) now permits testing a synchronous navigation
output at every required nadir epoch (1 s ticks, including the first and
last, and exact requested diagnostic times). Require J2000 r, v, a and
jerk from one consistent model, sample = now, valid quality, recorded
estimate provenance and inclusive expiry covering now. Receiving a
still-valid old state is insufficient.

Before integration, bind ground clearance to the actual supplied inputs,
test a changed orbit at acquisition and reject infeasible joins. Exercise
the moving reference with regenerated estimates and three-axis wheel
feedback in closed loop. The [three-axis recorder](wheel_faults.md) has yet to demonstrate
tracking or braking margins for this maneuver.

### Geometry and status

The [host checks](../native/observation/tests/guidance.rs) compared 316
requests on the moving plan and 767 on the half turn, plus exact phase
limits and one separate Law perturbation at 60 s (+0.0002 km/s² and
−0.000003 km/s³ along the orbit normal). Maximum absolute errors in release
were as follows, rounded up.

| Reference | Rotation rad | Rate rad/s | Acceleration rad/s² |
| --- | ---: | ---: | ---: |
| Ground including the perturbation | 5.56e−16 | 5.21e−18 | 3.26e−19 |
| Independent slews | 5.56e−16 | 8.85e−18 | 6.14e−19 |
| Independent Kepler nadir | 7.26e−16 | 8.90e−19 | 6.87e−22 |

Hold was exact. Signs, repeated and shuffled walks passed. Orientation
and rate met the continuity limits. Acceleration jumps were zero at 5 s,
0.00174533 rad/s² at each internal motion boundary and 0.00174538 rad/s²
at 55 s. The first half-turn comparison failed at 190 s by 0.00174533
rad/s². Ground selects its empty terminal ramp there. We now distinguish
the stopped endpoint (zero) from the closed braking limit (−0.1°/s²
about Z). Both pass with the original tolerances.

All injected faults returned the expected statuses. An invalid row
skipped control even with excess wheel feedback. A valid row preserved
the controller's over-capacity error on wheel index 2. In the separate
negative grant, the dot product with the forbidden direction is
cos((t − 30.5) × π/180) in cruise. Both integer endpoints are 0.5°
away but the ray enters the cone from 30.3 to 30.7 s. The grant ends
one ns before 30 s. The entire 30–31 s interval is uncovered.

Absolute component peaks over sampled rows, with ideal allocation from
zero wheel momentum, are below the individual limits.

| Plan and quantity | Body X, Y, Z | Wheels X, Y, Z₁, Z₂ |
| --- | --- | --- |
| Moving Jα (N m) | .004800, .007557, .004709 | .004800, .007557, .002354, .002354 |
| Moving Jω (N m s) | .047996, .055628, .047089 | .047996, .055628, .023545, .023545 |
| Half turn Jα (N m) | 0, 0, .008727 | 0, 0, .004363, .004363 |
| Half turn Jω (N m s) | 0, 0, .087266 | 0, 0, .043633, .043633 |

### Cost and reproduction

Apple M1 Pro arm64, macOS 26.6.2, Rust 1.100.0 default release. After
100 warm-up walks per kind, median ns/sample across each set of 1,000
walks were as follows. Timer overhead is included.

| Kind | Rows per walk | Five medians (ns/sample) |
| --- | ---: | --- |
| Hold | 17 | 26.94, 24.53, 24.53, 24.53, 24.53 |
| Motion | 217 | 62.02, 50.31, 42.82, 37.25, 33.02 |
| Nadir | 82 | 67.57, 60.98, 55.39, 55.39, 51.32 |

Motion medians fell from 62 to 33 ns/sample across runs. Use the full
range when comparing host measurements.

Zero allocator calls. Table 760 B, result 104 B. The cost executable's
Table::sample reserved 400 B (0x190). On the exercised paths the axis,
quaternion and finiteness helpers reserved no further stack. This excludes
system math and says nothing about a target deadline or total stack.

Run from the root. To inspect frames, use the executable path printed
for guidance_cost with otool -tvV.

```sh
tools/test --jobs 1 --only-changed orbital_bench -- test/guidance_test.exs
GUIDANCE_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test guidance --test guidance_cost -- --nocapture
```

The [ground generator](support/guidance.ex) writes shortest round-trip
decimals. Only for intentional regeneration, prefix the focused tools/test
command with UPDATE_GUIDANCE=1, inspect the changes to
[ground.txt](../native/observation/tests/guidance/ground.txt) and repeat
both commands without the update flag. The private tests use bench's
existing attitude and estimate tag dependencies. No observation data
or code is needed by the evaluator or independent oracle.
