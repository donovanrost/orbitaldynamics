# Planning a fixed-axis transition

Run `tools/check_rust_consumers` from the repository root. Repeat with
`--git` after committing to pin the checkout. In a separate Cargo project
use `orbital_attitude_slew = { path = "/path/to/repo/crates/orbital_attitude_slew" }`
`orbital_attitude_vehicle = { path = "/path/to/repo/crates/orbital_attitude_vehicle" }`
and `orbital_attitude_control = { path = "/path/to/repo/crates/orbital_attitude_control" }`
under dependencies and copy [main.rs](src/main.rs). The library re-exports
the vector and quaternion types. It requires a host linker and Rust 1.91.

## Scenario and handoff

Use elapsed seconds since 2000-01-01 12:00:00 TT. For a composed scenario
take one Earth orbiter at [7000, 0, 0] km, [0, 7.5, 1] km/s in EME2000,
μ = 398600.4418 km³/s², equatorial radius 6378.137 km and J₂ = 0.00108263.
Use an equatorial surface target at 0° E and a station at 15° E, 5° N,
both at zero geodetic height. For a simple orientation approximation
rotate fixed coordinates about +Z at 7.292115e-5 rad/s from aligned axes
at the origin. Assume a 10° elevation mask and 8,000,000 net bit/s above it.

This example isolates pointing. The two synthetic spacecraft-to-target
directions are supplied stress cases in inertial coordinates. They do not
claim visibility from that orbit. Replace them and their arrival times with
the access solver's inertial sightlines and opportunity epochs. Station,
orbit and link inputs belong to the surrounding application.

1. Construct `Vehicle` once. Rates are degrees/s and accelerations degrees/s².
   The body-aligned wheels have inertia tensor rows in kg m² for the vehicle,
   capacities in N m s, motor limits in N m and fractional reserves.
   The optional triad requires rest at both ends and constant inertial total
   momentum. Carry that vector unchanged to the next transition. With no
   wheel model the caller can specify endpoint rates in inertial axes.
2. Use active Hamilton [w,x,y,z]. The body-to-payload mount rotates −90°
   about Y so payload +Z is body +X. `attitude_for` projects inertial −Z
   onto the normal plane for payload +X. It rejects a projected unit
   reference shorter than 1e-8. The initial orientation is a supplied
   planning reference independent of any simulated state.
3. Pass `Endpoint` values, hold placement and ordered `Cone` rules to
   `plan`. Each cone names a body axis and a fixed inertial centre.
   Supply `None` for missing data. Rule indices refer to this ordered list.
   The two alternatives share the same start. The second crosses the
   forbidden interior and requires a stop at a via attitude.
4. Inspect `Plan.clearance`, `obstruction`, `search` and the transition's
   local phase clock. `pointing_at` takes an absolute epoch in the same
   seconds and a body vector. It uses the phase to the right at boundaries.
   Plans describe kinematic feasibility only. The bounded search can miss
   feasible routes. Moving cones, torque vetoes, disturbance integration,
   saved motion and parking remain ground responsibilities.
5. For the direct plan, sample inside acceleration with `reference_at`.
   Pass the result to `Demand::Track` with a fixed estimate at departure.
   Both derivatives are spatial, in rad/s and rad/s². Use `at_epoch` for a
   checked attitude and derivatives in degrees instead. A single command
   does not establish closed-loop feasibility.
