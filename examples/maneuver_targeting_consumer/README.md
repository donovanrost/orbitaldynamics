# Constrained transfer injection

Run `tools/check_rust_consumers` from the repository root. For a committed
revision use `tools/check_rust_consumers --git`. To run this application
alone, copy `src` and `Cargo.toml.in` into a fresh directory, rename the
manifest to `Cargo.toml`, and append these dependencies with absolute paths.

```toml
orbital_maneuver_design_targeting = { path = "/repo/crates/orbital_maneuver_design_targeting" }
orbital_foundation_estimate_tag = { path = "/repo/crates/orbital_foundation_estimate_tag" }
orbital_astro_numerical = { path = "/repo/crates/orbital_astro_numerical" }
```

Run `cargo generate-lockfile --offline` and `cargo run --release --locked --offline`.
The application needs Rust 1.91 or later and a linker.

## Inputs and independent checks

The supplied J2000 estimate is a circular equatorial state at scenario second
zero, tagged as a valid recorded estimate through second 300 inclusive. This
is an illustrative input with no sensor or navigation accuracy claim. The
estimate authorizes the simulated calculation at the sample time only in this
example. The later coast is an independent check.

Use the circular radii in Vallado's [Example 6-1](https://github.com/CelesTrak/fundamentals-of-astrodynamics/blob/9dedccd1894cc7a81209c9b104edeea02797c7bc/software/matlab/ex6_1.m)
and its [constants](https://github.com/CelesTrak/fundamentals-of-astrodynamics/blob/9dedccd1894cc7a81209c9b104edeea02797c7bc/software/matlab/constastro.m).
Add 191.3411 and 35781.34857 km to 6378.1363 km. Use μ = 398600.4415 km³/s².
The initial velocity lies along +Y. The transverse impulse starts at 1 km/s,
with bounds [0, 3.14159] and a step cap of 0.5 km/s adapted from NASA's
[GMAT tutorial](https://github.com/nasa/GMAT/blob/b8aec552a8f34a9212063adc3f249bd2315397a3/application/samples/Tut_SimpleOrbitTransfer.script).
GMAT uses JGM2 gravity and apsis events. This example targets only the
two-body injection at a fixed epoch.

At 60 s the target semimajor axis is the mean of the two radii. The evaluator
uses conserved energy and its analytic derivative. A separate DOP853 coast
to half the transfer period checks radius within 0.001 km and semimajor axis
within 0.00001 km. Vis-viva checks the transverse correction within 1e-8 km/s.
The 2.457 km/s injection and 1.478 km/s arrival speed deficit are checked to
three decimals. No arrival burn is applied. The 100 kg vehicle has 30 kg dry
mass. Convert the impulse norm to m/s and use 300 s specific impulse with
9.80665 m/s². Check the resulting mass within 1e-6 kg. Only convergence
produces a debit. Operational reserve and hardware checks belong to Budget.

The [reference](src/reference.txt) records the original Elixir solver's
accepted iterates and terminal row for the nominal and normal-bound cases.
Both callers check the control and residual budgets above, ranks, full steps
and exact active controls. In the second case the normal control starts at
its upper bound of 0.1 km/s and later moves inward. The [ground tests](../../packages/orbital_maneuver_design/test/injection_test.exs)
use propagated variational columns and the same explicit μ.

| Case | Outcome | Attempts / successful evaluations |
|---|---|---|
| transfer, active | Converged | 7 / 7 each |
| dry | All positive trials exhaust fuel | 21 / 1 |
| bound | Transverse upper bound of 2 km/s | 3 / 3 |
| rank | Equatorial z is insensitive to transverse impulse | 1 / 1 |
| stall | Equal and opposite z goals give no improvement | 21 / 21 |
| limit, converged | Zero corrections allowed, seed outside or inside tolerance | 1 / 1 each |

The dry case uses 1e-6 kg fuel and a 1e-8 km/s seed. A zero impulse has
undefined mass derivative on the ground. The independent ideal Δv budget
rejects each trial. For z, DOP853 with centered differences supplies the
gradient. Reflection symmetry independently predicts zero in-plane response
and cancellation for targets ±1 km with equal 0.5 km tolerance.
