# Fixed-site access from a J2 coast

Run `tools/check_rust_consumers` from the repository root. For a separate
application, copy [main.rs](src/main.rs) and use the same revision for both
dependencies in a Rust 1.91 or later Cargo package.

```toml
[dependencies]
orbital_events_access = { git = "<repository URL>", rev = "<commit>" }
orbital_j2 = { git = "<repository URL>", rev = "<commit>" }
```

The example coasts one spacecraft for a day from a synthetic local zero, starting at
[7000, 0, 0] km and [0, 7.55, 0] km/s in EME2000. RK4 takes 10 s steps.
Earth has μ = 398600.4418 km³/s², J2 = 0.00108262668, radius 6378.137 km
and inverse flattening 298.257223563. The fixed axes coincide with the
inertial axes at the origin and rotate passively by 7.292115e-5 rad/s
times elapsed seconds. This synthetic model omits precession, nutation,
polar motion and UT1 corrections. No file or ground process supplies an
orientation, a window or a choice.

1. Borrow 2–10,000 ordered `Anchor` values with `Arc::new`. One frame and
   time scale apply throughout. Supply integral seconds and a nonnegative
   fraction in femtoseconds below 10¹⁵. Projected binary64 times must increase.
2. Prepare `Site::geodetic` with latitude, east longitude and mask in degrees,
   height and semimajor axis in km, and dimensionless flattening. Both sites
   are on the equator at zero height. The target at 30° E uses 10° elevation.
   The station at 60° W uses 5°.
3. Call `Arc::grid` once, then `Grid::ground_search` for each site. Reject
   reports containing issues. The 60 s grid gives 14 windows per site,
   ordered by start. The first two target intervals are approximately
   239.659–801.397 and 6483.854–7045.114 s. The last station interval
   clips at 86400 s. A boundary without a crossing clips to the scan.
   A crossing carries direction, estimated time and a closed bracket.
   Its half-width bounds midpoint timing on the interpolant. It does
   not certify visibility throughout the bracket. Deduplicate a shared
   endpoint before combining adjacent batches.
4. Use `Arc::look(site, t)` anywhere inside the arc, including at a refined
   edge. Both sightlines run **site to spacecraft** in km. Negate the
   inertial ray and divide by nonzero range for spacecraft pointing.
   At coincidence the elevation convention is 90° and direction is undefined.
   Range and elevation are geometric. No atmosphere, antenna, power or
   attitude model is implicit.

For anchor-run semantics use `Arc::sample_windows`. The
[detector guide](../../packages/orbital_events/README.md#fixed-site-searches)
describes search limits and differences. Supplied EOP tables require
J2000 times, caller-owned leap rows and celestial pole data. The ground
timeline builder still prepares those tables. The example needs none.
