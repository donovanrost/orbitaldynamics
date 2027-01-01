# Replay a batch orbit fit

Run `tools/check_rust_consumers` at the repository root. Add `--git` to
pin local HEAD. The script stages the [measurement reader](../estimation_measurement_consumer/src/arc.rs),
[measurement arc](../../packages/orbital_estimation/test/fixtures/measurement_arc.md)
and [fit iterations](../../packages/orbital_estimation/test/fixtures/fit_arc.md)
in an independent Cargo project. It verifies the dependency tree and runs
offline after provisioning. Rust 1.91 and a host linker suffice.

[main.rs](src/main.rs) first evaluates the mixed arc with the measurement
library. Bind each Cartesian derivative block to its own transition slot.
For interval measurements retain both blocks in start and end order.
Pass residuals after periodic wrapping. For terrestrial PV use the inverse
linear transform on residuals, with the original lower noise factor. The
origin shift belongs only in the value transform. The first trial continues
with 21 accepted observations. Removing the sample table fails at index zero.

The second input is the final linearization of a simulated ground fit.
The caller supplies a fresh table of propagated trial states and variational
samples for each evaluation. This replay uses recorded tables and checks
the evaluated J2000 state, residuals, costs, decision and uncertainty at
830000000 UTC seconds on the Foundation epoch scale, plus mapped covariance
at +192 s. Position is in km and velocity in km/s. On convergence or update
exhaustion keep the current trial. Only `Continue` advances the estimate.

The example checks decisions exactly. The continuous comparison budget is
`epsilon * max(1, abs(reference))` per component, with epsilon 2e-8 for the
mixed measurement replay and 1e-12 for the prepared terminal fit. These
fixtures check parity. The terrestrial fixes in the mixed arc derive from
the trial itself. Use the [independent linear](../../packages/orbital_estimation/test/linear_reference_test.exs)
and [Orekit](../../packages/orbital_estimation/test/orekit_test.exs) tests
for scientific verification. This batch result supplies no navigation
validity interval or authorization to maneuver.
