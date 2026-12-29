# Potential, assigned and delivered downlink

Run `tools/check_rust_consumers` from the repository root or add
`--git` for the committed revision. The helper copies this [main](src/main.rs)
and [manifest](Cargo.toml.in) to an independent project, adds the five path
or pinned dependencies and runs offline after provisioning. No ground
runtime or private inputs are required.

This synthetic case isolates service after access discovery. Spacecraft
`orbiter` starts at J2000 UT1 in an equatorial inertial frame. The initial
Earth-fixed longitude is −0.30 rad. The inertial position in km and velocity
in km/s are a 500 km circular initial condition with tangential speed
√(μ/r). The J2 coast uses a 5 s maximum RK4 step, μ = 398600.4418 km³/s²,
equatorial radius 6378.137 km and J2 = 0.00108262668. The station `equator`
is at zero latitude and longitude. A fixed equatorial target at longitude
−0.25 rad supplies the context for the already stored 1 decimal MB. Target
access and collection are outside this example. The two alternative contact
grants are `early` (50–280 s) and `late` (280–600 s) from the epoch.

Use the sightline from spacecraft to station. Rotate the station into
inertial axes by ERA alone, with UT1 supplied directly. This neglects pole
motion and precession-nutation. Subtract spacecraft position, take the norm
for range in km and normalize for LOS. The station sees the opposite ray,
so elevation is asin(−LOS · station up) in degrees. Replace the simple
rotation and grant intervals with your orientation and access provider as
needed. Every requested epoch including contact end needs geometry.

Each antenna's +Z points along nadir or the station-to-spacecraft ray.
+X follows north cross +Z before mount roll and +Y completes the triad.
The active scalar-first Hamilton mount maps parent coordinates to antenna
coordinates with +0.1 rad spacecraft roll and zero station roll.
`Triad::from_rotation` supplies the inverse-rotated basis rows. Express
them in the same frame as LOS. Both terminals use ideal RHCP, Gaussian
gains and a vacuum path. The 2 dB Es/N0 threshold and 1 dB required margin
are illustrative declarations. Net bits per symbol already include framing.

`Transmission::prepare` filters the clocks. Call `solve` once per contact
with a fallible geometry callback. Each closing interval pays acquisition
once. The caller assigns only the early offer, passes its ordered
`intervals()` to the recorder with unit efficiency and checks that exactly
8,000,000 bits drain. Potential sums both offers. Assigned service is the
integral of the early net bit/s over its usable seconds. The smaller
delivered volume is limited by inventory. A new contact boundary or radio
policy requires a new solve.

The example checks both grants with an independent 1 ms midpoint integral
at the selected clock. It applies acquisition separately to each closing
run and compares the segment count and volume. The bound allows one
sampling interval plus the search tolerance per edge. The check reuses
the radio and geometry, and caches complete J2 steps for the dense sweep.
