# Fixed observation replay

This downstream host application combines the portable minute navigator, attitude
control and SHDW v2 with a separate adaptive attitude simulation. The controller
requests simulated wheel torques. The observer makes advisory recommendations
and has no actuator handle. The simulated ledger changes only inside the application. No recommendation
changes physical resources, control, reservations or ground records.

## Reproduce

Run `tools/check_rust_consumers` and `tools/check_rust_consumers --git` from the
repository root. Both stage the three [bench fixtures](../../packages/orbital_bench/native/observation/fixtures)
as immutable data and verify [SHA-256](src/SHA256SUMS). The checker enforces
the exact dependency tree. The example needs no bench code, BEAM, Rustler,
network service or external crate. To keep a local build for inspection, run
the following from the root with Rust 1.91.0 or 1.100.0.

```sh
root=$PWD
dir=$(mktemp -d)
cp -R examples/fixed_observation_consumer/src "$dir/"
cp examples/fixed_observation_consumer/Cargo.toml.in "$dir/Cargo.toml"
for file in input output truth; do
  cp "packages/orbital_bench/native/observation/fixtures/$file.bin" "$dir/"
done
(
  cd "$dir"
  shasum -a 256 -c src/SHA256SUMS
  for lib in attitude_simulation attitude_control foundation_rotation foundation_estimate_tag estimation_navigation resources_shadow_observation resources_projection; do
    echo "orbital_$lib = { path = \"$root/crates/orbital_$lib\" }" >> Cargo.toml
  done
  cargo generate-lockfile --offline
  cargo run --release --locked --offline
  app=target/release/fixed_observation_consumer
  "$app" --emit outage > outage.bin
  "$app" --audit retry > audit.bin
  "$app" --replay realized | od -An -t x1
  "$app" --replay slot > withheld.bin || test "$?" = 2
  test ! -s withheld.bin
)
tools/test --jobs 1 --only-changed orbital_dynamics -- --include integration test/fixed_observation_test.exs
```

The self-test prints expected fixture identities and the first differing tick
and byte within the projected row. The [ground witness](../../packages/orbital_dynamics/test/support/fixed_observation.ex)
reconstructs all holds independently, evaluates complete activity and resource
facts and compares ordered results under reversed placement and retry after
worker loss. Two loopback workers share one machine and filesystem.

## Verified recommendations

The [catalogue](src/cases.txt) supplies an id, physical scenario, battery
and recorder inputs and one interruption history. [Expected events](src/expected.txt)
are self-test assertions only. The observer sees labelled estimates, fixes
and a plan. The [gate](src/advisory.rs) receives a bound frame after
navigation and control at 300 and 360 s. Reconnection at 365 s checks the
retained session without another decision. No process clock is consulted.

* `--replay ID` emits only completed notices. Each is a little-endian u8
  outcome (0 inhibit, 1 defer, 2 verified execute), u32 reason mask and
  u64 deadline in scenario ns (zero unless deferred). A cut contributes
  no notice. A successful retry before either write can release once.
  An unresolved cut, protocol error or the deliberately false claim exits
  2 with empty stdout. After both writes, a trusted restart returns the
  completed defer and inhibit (128) even if verification preceded the cut.
  The interrupted attempt contributes no execute. A duplicate after release
  also inhibits with mask 128.
* `--audit ID` is diagnostic. It contains the legacy emit format below,
  **including raw advice even when withheld**, then ASCII ADV, version 1,
  four binding bytes (battery then recorder for each instant), step count,
  verified release count and reconnect flag, all u8. Binding codes 0–5
  mean bound, missing, unconfirmed, invalid, conflict and excess. The
  fixed four-step log includes retries. Each 40-byte step contains the
  13-byte notice layout above (additional codes 3 cut, 4 ledger withheld,
  5 clock regression), u64 floor (maximum means absent), slot generation
  and independent high water, then u8 consumed, readback and closed.
  Readback codes 0–5 mean none, verified, absent, torn, corrupt and
  unchanged. The remaining bytes are the notice stream when available.
  The false-claim control retains its hypothetical notices only in audit.
* The remaining modes are legacy audits. Never consume a raw OUT reply
  as a released recommendation.

At 300 s both channels have nominal evidence. At 360 s `ok` is 49–51 Wh
remaining or 49–51 decimal MB used, sampled and delivered one second ago.
Integers give point readings in mWh or bytes. `edge` and `old` move the
sample alone to age 2 s and 2 s + 1 ns. A dash means absent. Plus separates
up to two reports per channel. Latest valid confirmation wins, identical
duplicates collapse and conflicting ties refuse. Invalid confirmations
reject the channel even if older. A repeated sample must match every
field including witness and arrival. A later arrival at the same sample
instant is a conflict. The fixed instrument rules live in `Policy::fixed`
in the [binder](src/evidence.rs). Offers, projections, approvals and recommendations
are ignored. See the [input decoder](src/evidence.rs) for all mutations.
The [combined review](../../docs/feature_set/fixed_advisory_integration.md)
records outcome counts, worker coverage, trust assumptions and costs.

## Cases and data

- `--project` accepts nominal, exact, lapse, expired, stale, fix, rate, before
  and overflow. It emits the [OUT v4](../../packages/orbital_bench/dev/observation.md#private-binary-layout)
  rows without the four-byte header or monitor bytes 137 through 146.
  Navigation and assessment rows are complete. An error replaces all rows
  with the five-byte ERR record. Later recorded measurements stay fixed.
  Rate at 17 s is a packet sensitivity test only. The stale edit suppresses
  at 360 s and defers. Subsequent recorded readings cannot establish sensor
  accuracy under changed motion.
- `--emit-recorded` accepts the first six cases above. `--emit` accepts sim,
  exact, lapse, expired, stale, faults, outage and partial. These last eight
  regenerate observations from the simulated plant. Faults groups cache,
  estimate, timestamp and recovery tests. Outage removes tracker delivery
  at 363–365 s after the assessment. Partial adds half a second after 370 s.
  An extra isolation test repeats simulated packets under different hidden
  initial momentum and rate. Score only the original trajectory.
- Both emit modes write a little-endian u32 count, then one row per sample
  (u64 scenario ns, u8 mode and twelve binary64 values for axial angle in rad,
  rate in rad/s, four wheel momenta in N m s, four applied torques in N m
  and estimated quaternion w and z). Two composed 1,032-byte frames and the
  projected rows follow. The terminal diagnostics retain the preceding
  torque. The terminal decision starts no hold. The [post-run check](src/review.rs)
  compares each 418-byte reply with the result of simulated continuity,
  independently of the in-loop gate. See the [independent review](../../docs/feature_set/shared_rust_disconnected_review.md)
  for the fault controls and complete ground comparison.

## Limits

The [recording](src/recording.rs) fixes GPS origin, J2000 km and km/s, diagonal
fix covariance, identity inertial reference and the 5I axial vehicle.
[Instruments](src/sensors.rs) replay the recorder's bounded synthetic error
model, including zero transverse rate and tach channels. They check accepted
midpoint timing but deliver only the endpoint gyro and tracker. The stand-in
passes them through without fusion. The measured tick omits the estimator's
bound, innovation and expiry. Only this fixed profile can supply its known
50 µdeg bound and 1,000 ns validity directly. No camera, moving reference,
hardware or emulated execution is tested.

[Policy](src/policy.rs) uses the host wheel cache and resumes on the second
usable tick after a feedback fault. An estimate fault alone pauses recovery.
A stale estimate suppresses. A future stamp or bad ordering ends replay.
BadClock takes priority over other cache causes. Invalid cached values are
zeroed and range checks run even with an invalid estimate. The terminal
decision takes priority over stale or suppressed modes. These host rules can
differ from bench under simultaneous faults. The input admits no missed
publication, independent rotor or drive monitor data.

[Observer](src/observer.rs) uses the [fixed tracking envelope](../../packages/orbital_bench/dev/observation.md#tracking-evidence).
Orbit validity is required over the decision clock only. Exact executes at
360 s with validity ending at that instant. Increasing clock high by one
nanosecond inhibits. Neither result guarantees orbit coverage to 370 s.
The [evaluator](src/evaluate.rs) checks all physical holds through collection,
including interior zero-rate extrema, separately from active estimate coverage.
The axial reduction follows [Euler's equations](https://ocw.mit.edu/courses/16-07-dynamics-fall-2009/5e1d8699338146e5127080b880b906d6_MIT16_07F09_Lec28.pdf).
The outage deliberately leaves three inactive holds. No abort or recovery
authority follows from scoring.

## Reference comparisons

All seven successful recorded projections compare 53,653 bytes each. Before
and overflow compare five-byte errors. Nominal matches throughout. Exact and
lapse first differ from nominal at minute two, expired and fix at minute one,
stale at 360 s and rate at 17 s in body torque z.

On arm64 macOS the regenerated loop first differed at 1 s, byte 17 within
the projected row. The largest absolute command difference was 1.63 × 10⁻¹⁸
N m against a 10⁻¹⁵ limit. Maximum differences against the recorder were
1.74 × 10⁻¹⁷ rad, 1.31 × 10⁻¹⁸ rad/s and 7.38 × 10⁻¹⁸ N m s against limits
of 10⁻¹², 10⁻¹⁴ and 10⁻¹⁴ respectively. Navigation and both complete shadow
replies matched exactly. Collection peaked at 19.766 µdeg nominally and
20.396 µdeg with the outage, below the same 4,373 µdeg projection.
These comparisons assume the [recorded math profile](../../packages/orbital_bench/dev/observation.md#evidence-and-limits).
Revert the example, registrations, ground witness and documentation together
to remove this experiment. No artifact migration is needed.

## Host cost

Before adding post-run continuity checks, on macOS arm64 with Rust 1.100.0 release, 500 warmed runs including decode,
simulation and in-memory trace construction had median times of 255.75 µs
for nominal replay, 260.88 µs for regenerated sensors, 259.83 µs for the
fault schedule and 260.33 µs for the outage. The bench walk alone took
about 41 µs and omits adaptive simulation. These workloads differ.
Separate instrumented runs measured a 416 ns median and 1,208 ns p99 for
1,000 assessments including composition. The self-test used 2,523,136 bytes
maximum RSS. Pre-sized logs and plant setup gave the same 28 allocator calls
including frees at 300 and 370 holds. These are descriptive host observations.
