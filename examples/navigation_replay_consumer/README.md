# Recorded minute navigation

This downstream application runs the [v1 estimate contract](../../packages/orbital_estimation/docs/navigation_contract.md)
through the existing portable `Navigator::gnss_minute`. The fixed K0 profile
uses two 30 s RK4 steps, Earth J₂, inertial white acceleration q = 1e−11 km²/s³
and direct six-axis PV updates. A fix is gated when NIS exceeds 20.06.
The caller owns the clock, input alignment and scratch. There is no receiver,
attitude estimate, hidden trajectory or authority to command a maneuver.

## Run from the repository root

With Rust 1.91 or later and a host linker, copy the example to an empty project.
The only transitive library is the portable estimate tag.

```sh
app=$(mktemp -d)
cp -R examples/navigation_replay_consumer/src "$app/"
cp examples/navigation_replay_consumer/Cargo.toml.in "$app/Cargo.toml"
echo "orbital_estimation_navigation = { path = \"$PWD/crates/orbital_estimation_navigation\" }" >> "$app/Cargo.toml"
cargo generate-lockfile --offline --manifest-path "$app/Cargo.toml"
cargo run --locked --offline --release --manifest-path "$app/Cargo.toml"
```

The default run checks every record. Append `-- --emit` to print the trace
for inspection without checking against the frozen file. Set `NAV_TIME=1`
on the default run for 11 batches of 200 prepared replays. The denominator
includes initialization, refusals and restarts. Parsing, comparison and output
are outside that timer. For all registered applications use
`tools/check_rust_consumers` and `tools/check_rust_consumers --git`.
The latter provisions a fresh cache from the full local checkout at HEAD,
then locks, checks and runs offline. Neither requires BEAM.

## Recorded inputs

[fixes.txt](src/fixes.txt) holds a GPS tag and six binary64 coordinates
per line. Time is signed nanoseconds since noon 2000-01-01 GPS. Both axes
of every covariance follow centre-of-mass Earth inertial J2000 x, y, z
(km), vx, vy, vz (km/s). The diagonal standard deviations are 0.005 km
and 0.00005 km/s per axis. Errors are assumed independent across epochs.
The initial trusted prior takes the first recorded PV and diagonal lower
factor of those standard deviations. Its observation is never applied again.

The [provenance test](../../packages/orbital_dynamics/test/navigation_replay_test.exs)
converts the first eleven [synthetic UTC samples](../../packages/orbital_estimation/test/fixtures/full_force_pv.csv)
through GPS and adds six normal draws per row in axis order, using
`:exsss` seeded with `{317, 419, 33}` as in the [ground study](../../packages/orbital_estimation/docs/navigation_step.md).
It allows 2e−15 times max(1, |coordinate|) for generator arithmetic.
Only this separate check reads the synthetic trajectory.

[arcs.txt](src/arcs.txt) has one named block per independent job. Each
line begins with the operation and absolute tick. Unless overridden, the
fix is the record at that tick with the diagonal covariance above.

- `prior` takes a last-accepted tag and uses the record at its stated epoch.
  The `clip` arc relabels the first PV near the signed limit to test saturation.
  `singular`, `nonfinite` and `bad-pivot` substitute zero state, a NaN
  component or a zero second diagonal. `restart` offers the committed orbit
  at the stated tag as a prior.
- `fix` supplies the record and `missing` supplies no observation. `late`,
  `future` and `nan` override the fix tag with the next column. The NaN
  in x takes precedence over that time error.
- `asymmetric` changes only R[x,y] to 1e−6. `indefinite` sets R[y,y] to −1.
  `correlated` sets symmetric x/y and y/vy entries to 5e−6 and −5e−8
  in the corresponding products of coordinate units.
- `five`, `hundred`, `below` and `above` supply six explicit replacement
  coordinates. They are the first coast plus the last column of
  chol(P + R) scaled by 5, 100 or √(20.06 × (1 ± 1e−6)). The ground test
  checks the intended squared distances independently.
- `overflow` supplies the largest finite binary64 value on all axes.
  `tiny` uses the recorded fix with diagonal variances 1e−40. These exercise
  infinite gated NIS and correction failure respectively. Ground checks
  their coast and bookkeeping only. The singular prior tests prediction
  failure before expiry, retaining the old sample and counts.

## Estimate and refusal handoff

[expected.txt](src/expected.txt) is the frozen Rust regression trace.
Read a row by arc and zero-based operation index. The whitespace-separated
fields in order are

```text
arc index report nis source quality sample valid_through
version valid outcome committed_nis state_tag last_accepted accepted rejected missing
x y z vx vy vz L00 L10 L11 ... L55
```

Each record occupies one line. Missing estimates stop after valid_through.
A dash is absent NIS and `inf` denotes positive infinity. The estimate is
version 1. The shared TagV1 source is RecordedEstimate. The 21 lower entries
are row-packed, including positive diagonals, with P = LLᵀ. A refused
call can report a different status from the last committed outcome.

| Row | Simulation use |
| --- | --- |
| expiry 1 | Fresh accepted sample at 820929678000000000 GPS ns |
| expiry 6 | Valid through this sample at 820929978000000000 inclusive, despite two rejections |
| expiry 7 | At 360 s the prediction advances but is invalid. Ignore even a good fix |
| expiry 8–9 | Restart required, unchanged expired estimate |
| expiry 10–12 | Expired prior refused, trusted replacement initialized, next fix accepted |
| boundary 6 | A good fix at exactly 300 s resets age |

Require valid quality and sample ≤ query ≤ valid_through. Expiry is based
on last acceptance, clipped at the signed maximum. A state or factor alone
cannot establish freshness. The arrival arc restarts from a vetted valid
orbit and checks continued state and factor bits. Initialization resets
outcome and counts. An in-process copy retains both. There is no persistent
checkpoint restore.

## Independent checks

Run `tools/test --jobs 1 --only-changed orbital_dynamics -- test/navigation_replay_test.exs --include integration`.
The [ground witness](../../packages/orbital_dynamics/test/support/navigation_replay.ex)
uses its own arrival and validity rules. Each eligible minute calls public
Filter.run/4 with matched RK4, degree two, inertial SNC, editing and
relinearization at every update. GPS epochs are converted to TAI. The next
minute uses the preceding ground covariance reconstructed from its factor.
The observation mask never reads frozen results. This checks matched
equations only. Independent integration and DOP853 comparisons remain in
the [host study](../../packages/orbital_estimation/docs/navigation_step.md#held-out-replay).

Discrete outcomes must agree exactly. State and factor errors use row σ,
NIS uses max(1, |reference|), and first innovation and innovation covariance
use marginal σ and pairwise σ products. The limit is 1e−6. The Rust example
also checks the first update with dense Cholesky solves on the uncorrected
prediction, using 1e−9 for normalized state, covariance and NIS. Rust replay
requires exact round-trip output, including signed zeros.

Two loopback peers swap whole arcs. The test loses one result after
computation, retries only that arc on the survivor and compares ordered
artifacts with local results. Work can repeat. OTP owns placement and
recovery. This exercises neither multi-host performance nor flight hardware.
