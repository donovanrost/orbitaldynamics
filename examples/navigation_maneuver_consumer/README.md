# From a recorded orbit estimate to a simulated correction

This application takes the [recorded minute replay](../navigation_replay_consumer/README.md)
through a bounded impulse and an ordered propellant budget. Each case starts
an independent simulation. No later fix is applied to a maneuvered vehicle.
Only the evaluator reads the synthetic reference trajectory.

## Reproduce from the repository root

Use Rust 1.91 or later and a host linker. The prepared data and independent
dense update check are staged beside the application. No registry packages,
BEAM, Rustler or experiment harness are needed.

```sh
app=$(mktemp -d)
cp -R examples/navigation_maneuver_consumer/src "$app/"
cp examples/navigation_maneuver_consumer/Cargo.toml.in "$app/Cargo.toml"
for file in arcs.txt fixes.txt expected.txt dense.rs; do
  cp "examples/navigation_replay_consumer/src/$file" "$app/"
done
cp packages/orbital_estimation/test/fixtures/full_force_pv.csv "$app/"
for lib in orbital_estimation_navigation orbital_foundation_estimate_tag \
           orbital_astro_numerical orbital_maneuver_design_targeting orbital_maneuver_design_budget; do
  echo "$lib = { path = \"$PWD/crates/$lib\" }" >> "$app/Cargo.toml"
done
cargo generate-lockfile --offline --manifest-path "$app/Cargo.toml"
cargo run --release --locked --offline --manifest-path "$app/Cargo.toml"
```

Use `tools/check_rust_consumers` for all path applications and
`tools/check_rust_consumers --git` for the full local checkout pinned at
HEAD. Git mode provisions a fresh cache from a file URL before offline runs.
Set `REPLAY_TIME=1` for eleven warm runs of the ten cases. The total includes
trace formatting and the evaluator, excluding input parsing, the separate
dense regression check and printing. Append `-- --emit` to inspect a candidate
trace without comparing it to the committed version.

## Decision inputs

The expiry block uses the first noisy fix as an independent trusted prior
and never updates with it again. Subsequent fixes use the same diagonal
standard deviations of 0.005 km and 0.00005 km/s per axis. Earth inertial
J2000 position x, y, z precedes velocity vx, vy, vz on both covariance axes.
The 21 row-packed lower entries describe P = LLᵀ. The sealed
[minute contract](../../packages/orbital_estimation/docs/navigation_contract.md)
keeps K0, two 30 s RK4 steps, white acceleration noise and a 20.06 NIS gate.
The original replay also covers outliers, singular input, duplicate arrivals
and the separate good fix at the inclusive boundary.

[Epoch rows](src/epochs.txt) give GPS seconds, UTC seconds, TDB seconds
and TDB fractional femtoseconds from noon 2000-01-01 in each scale.
For these samples GPS is UTC + 18 s and TAI is GPS + 19 s. Ground filtering
uses TAI. Foundation converts the GPS sample to TDB for the scenario and
burn. The standalone time-invariant model uses elapsed seconds from that
sample. The tag and caller clock use signed GPS nanoseconds.

| Case | Observation prefix and result |
| --- | --- |
| fresh | Row 1 accepts a fix. Price the correction after a 1 kg allocation. |
| boundary | Row 6 coasts to last acceptance + 300 s inclusive. |
| restart | Row 12 accepts after replacing the expired prior and resetting counters. |
| expired | Row 7 advances to +360 s with invalid quality. |
| skipped, early | Query a valid tag 1 ns past expiry or 1 ns before its sample. |
| uninitialized | No estimate exists. |
| no-solution | The 7,100 km goal stalls at the upper bound. |
| exhausted | An intervening 69.99 kg allocation leaves too little usable mass. Preserve that debit and skip unit checks on the refused impulse. |
| duty | A one-second duty window fails the unit limit. The simulated charge remains. |

Only a valid recorded estimate covering the decision instant enters targeting.
The admitted cases burn at their sample. Early, stale, invalid and missing
inputs skip solving and pricing. A failed solve skips pricing.

## Design and independent checks

The target is a radius of 6,800 km at +900 s within 1e−5 km. The single
transverse RTN control starts at 0.01 km/s with bounds [0, 0.1] and a 0.02
km/s step cap. Earth gravity uses μ = 398600.4418 km³/s², J₂ = 0.00108262668
and radius 6378.1363 km. DOP853 supplies trial states. Rust differentiates
the radius with a central difference of 1e−5 km/s and ground uses variational
columns. A separate J₂ RK4 evaluator halves steps from 4 to 2 to 1 s,
checks the position vector within 1e−6 km and reconstructs transverse
direction from angular momentum. The same inertial impulse is applied
to the reference state for a hypothetical miss even if budgeting later
refuses it. No attitude or execution accuracy is inferred.

The evaluator checks accepted updates by a dense solve on the uncorrected
prediction and compares every expiry record with the original trace.
It reports normalized estimation error squared from L⁻¹ times state error,
and radius σ from the norm of gL for the numerical radius gradient g
at fixed inertial impulse. The 22.46 and three-sigma screens are diagnostic
only. The same J₂ law for reference and design excludes subsequent force
mismatch. These few correlated samples cannot establish consistency.

The catalog's four canted units supply the compiled bol operating point.
Dry mass is 29 kg, with 71 kg loaded and 1 kg protected. The solved plan
assumes 100 kg. The budget converts km/s to m/s and reprices the impulse
at the remaining wet mass. An independent [ideal rocket equation](https://www1.grc.nasa.gov/beginners-guide-to-aeronautics/ideal-rocket-equation/)
check uses 220 s times cos(10°), standard gravity 9.80665 m/s² and a
1e−9 kg tolerance. Equivalent flow duration is a sizing measure only.

For the fresh estimate, the solver reached the design radius in four
evaluations with 31.42944 m/s. Repricing at 99 kg charged 1.45368 kg,
leaving 67.54632 kg usable. At the same epoch the maximum control reached
only 6,857.71 km. The larger goal stalled after six evaluations.

| Decision | NEES | Predicted radius σ (m) | Reference miss (m) |
| --- | ---: | ---: | ---: |
| Fresh | 4.70 | 42.34 | −55.97 |
| Inclusive boundary | 2.39 | 97.26 | −93.31 |
| After trusted restart | 6.70 | 42.32 | −38.50 |

The solver tolerance applies to the estimated trajectory. Coasting to the
validity boundary more than doubled the predicted radius uncertainty.

## Trace and recovery

[Trace v1](src/trace.txt) starts with mode and system digest. Gate lines
give event count, sample, inclusive expiry, query and verdict. Solve lines
give status and attempt count. Each trial gives transverse km/s, radius
residual in km and slope in seconds. No line search probe is rejected on
these inputs. Budget lines give outcome, mass before, required, charged,
usable after (kg), equivalent seconds and shortfall in kg and m/s.

Run the matched local and loopback checks with

```sh
tools/test --jobs 1 --only-changed orbital_dynamics -- test/navigation_maneuver_test.exs test/navigation_replay_test.exs --include integration --seed 0
```

The [ground caller](../../packages/orbital_dynamics/test/support/navigation_maneuver.ex)
uses GNSS.pv, Filter.run, ManeuverDesign.solve and Budget.evaluate. It binds
the estimate and input history to the plan and report. Freshness is a rule
of this simulation. A general batch fit has no expiry and cannot establish
authority. The solver has no production estimate admission policy.

Decisions and same-build replays agree exactly. Across implementations,
use the original 1e−6 normalized state and factor limit, twice the goal
tolerance for trial residual differences and that difference divided by
absolute slope for controls. Allow 1e−6 kg across budgets, that mass divided
by flow for seconds and 1e−4 m/s for shortfall. The trace allows 1e−5 s
for finite-difference slope variation across hosts.

Two loopback peers swap placement. One stops after computing the exhausted
result, before delivery. Only that job is retried on the survivor. This
can repeat work and says nothing about multi-host performance. Trusted
initialization resets navigation counters. It does not restore a checkpoint.
The orbit determination study separately refuses resume. There is no
command, flight or operational approval interface here.
