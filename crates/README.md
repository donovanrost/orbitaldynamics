# Reusable Rust libraries

Use one root Cargo workspace and lock. Put the primary package
in `crates/<family>/` and real companions in
`crates/<family>/<family>-<component>/`. Match each package name to its
directory. Use the short family name for the primary and descriptive English
components for companions. Omit `orbital_` on new or reorganized libraries.
Keep unmoved flat packages under their existing names.

Run `cargo test --locked --offline`
from the repository root. The [member list](members) records class, Mix owner,
minimum Rust and directory. See the [inventory](../docs/rust.md#crate-inventory)
for library entry points and [standalone examples](../docs/rust.md#use-from-another-cargo-project)
for the portable controller, host astronomy libraries and
[host attitude simulation](orbital_attitude_simulation/src/lib.rs).
The [simulation example](../examples/attitude_simulation_consumer/src/main.rs)
exchanges [portable vectors and quaternions](orbital_foundation_rotation/src/lib.rs)
across control, wheel plant and simulation, then shows passive, commanded and ideal tracking arcs. The
[SGP4 example](../examples/sgp4_consumer/src/main.rs) prepares near-Earth
and resonant mean elements and checks TEME states against published values.

The [moving station example](../examples/moving_frame_consumer/README.md)
uses [Ardatz](ardatz/src/lib.rs) to compose dated transforms and checks
the resulting velocity against independently calculated positions.

[Orbita](../docs/rust.md#dated-point-mass-orbits) propagates a dated orbit
and evaluates terminal force derivatives. Compare the [short call](../examples/orbita_consumer/src/main.rs)
with [direct custom dynamics](../examples/orbit_direct_consumer/src/main.rs).

The [point-mass example](../examples/grabitate_consumer/src/main.rs) uses
Neurri positions and displacements for acceleration and local derivatives.

The [propulsion example](../examples/propulsion_consumer/src/main.rs)
combines canted thrusters and applies ordered demands to a reserve-protected tank.

The [batch fit example](../examples/estimation_fit_consumer/README.md)
replays mixed observations and the final state and covariance of a GNSS fit.

The [ground filter example](../examples/estimation_filter_consumer/README.md)
checks extended and projected measurement updates, strict editing and ordered replay.

The [UTC orbit example](../examples/platform_illumination_consumer/README.md)
checks reflector visibility, wheel momentum, Earth-limb clearance and
a moving solar panel through structural shade and eclipse. It also checks
[direct bus charging, load shedding and restart](../examples/platform_illumination_consumer/src/bus.rs).

The [articulated array example](../examples/articulated_array_consumer/README.md)
audits a stationary enclosure and resumes after a reserve refusal.

The [power loop example](../examples/power_loop_consumer/README.md)
substitutes a metered supply and a capacitor for solar and battery models.

The [thermal example](../examples/thermal_network_consumer/README.md)
samples heater power, accounts for joules and resumes a host thermal network.

The [access example](../examples/access_windows_consumer/README.md)
queries both a J2 coast and a dated SGP4 orbit to find fixed-site windows.

The [maneuver targeting example](../examples/maneuver_targeting_consumer/README.md)
checks bounded transfer injection with an independent two-body coast.
The [budget example](../examples/maneuver_budget_consumer/README.md) checks a
catalog-bound solution and a refused burn with no debit.

The [contact network](orbital_contacts_network/src/lib.rs) assigns terminal pools
over directed service, with staged requests for deferred optical windows.
The [standalone application](../examples/contact_network_consumer/README.md)
routes snapshots, books bundles and checks residual service.

The [shared-demand example](../examples/shared_demand_consumer/README.md)
checks capped service, gap equality and resource trimming across spacecraft.

The [contention example](../examples/contact_contention_consumer/src/main.rs)
groups overlapping windows, ranks candidates and packs the station recommendation.

The [search example](../examples/search_generation_consumer/README.md) generates a bounded neighborhood, ranks the offered plans and enumerates a burn grid.
The [candidate ranking example](../examples/candidate_ranking_consumer/src/main.rs)
orders mixed integer and floating scores on both sides of the binary64 precision limit.

The [downlink example](../examples/link_pass_consumer/README.md) solves
fixed-clock service from geometry and follows one allocation into the recorder.

The [station packing example](../examples/contact_capacity_consumer/src/main.rs)
packs two groups with caller-supplied priorities and fractional demand.

The [solar example](../examples/solar_array_consumer/README.md) checks a
changing eclipse, attitude reversal, clipped string operation and restart.

The [recorder example](../examples/data_storage_consumer/src/main.rs)
checks constant-rate intervals, saturation, atomic changes in decimal MB
and FIFO attribution. The [energy example](../examples/energy_consumer/src/main.rs)
checks signed Wh transitions in caller storage.

The [strategy example](../examples/campaign_strategy_consumer/README.md)
combines branch scoring, hard downlink thresholds and ranking to show
a veto, a tie and an empty eligible set. The [repair example](../examples/replanning_repair_consumer/README.md)
ranks offers for a shortened grant, preserves a held interval and scores
completed changes separately.

Portable libraries use `no_std` and compile for Thumb. Host libraries use the
ground math profile. The observation harness stays with the bench package.
[Attitude test support](orbital_attitude_test_support/src/lib.rs) is a separate
`no_std` library with an allocating fixture reader. Only tests and the private
controller target's host build script use it.
