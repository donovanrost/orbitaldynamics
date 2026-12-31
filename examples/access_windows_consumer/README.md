# Fixed-site access from J2 and SGP4

Run `tools/check_rust_consumers` from the repository root. For a separate
application, copy the [source directory](src/) and use the same revision for all
dependencies in a Rust 1.91 or later Cargo package.

```toml
[dependencies]
orbital_events_access = { git = "<repository URL>", rev = "<commit>" }
orbital_j2 = { git = "<repository URL>", rev = "<commit>" }
orbital_orientation = { git = "<repository URL>", rev = "<commit>" }
orbital_trajectory = { git = "<repository URL>", rev = "<commit>" }
orbital_sgp4_ephemeris = { git = "<repository URL>", rev = "<commit>" }
```

## Sampled J2 coast

The example coasts one spacecraft for a day from a synthetic local zero, starting at
[7000, 0, 0] km and [0, 7.55, 0] km/s in EME2000. RK4 takes 10 s steps.
Earth has μ = 398600.4418 km³/s², J2 = 0.00108262668, radius 6378.137 km
and inverse flattening 298.257223563. The fixed axes coincide with the
inertial axes at the origin and rotate passively by 7.292115e-5 rad/s
times elapsed seconds. This synthetic model omits precession, nutation,
polar motion and UT1 corrections. No file or ground process supplies an
orientation, a window or a choice.

1. Borrow 2–10,000 ordered `Anchor` values with `Anchors::new`. One frame and
   time scale apply throughout. Supply integral seconds and a nonnegative
   fraction in femtoseconds below 10¹⁵. Projected binary64 times must increase.
2. Prepare `Site::geodetic` with latitude, east longitude and mask in degrees,
   height and semimajor axis in km, and dimensionless flattening. Both sites
   are on the equator at zero height. The target at 30° E uses 10° elevation.
   The station at 60° W uses 5°.
3. Bind `Access::new` and call `ground_grid` once, then `Grid::ground_search` for each site. Reject
   reports containing issues. The 60 s grid gives 14 windows per site,
   ordered by start. The first two target intervals are approximately
   239.659–801.397 and 6483.854–7045.114 s. The last station interval
   clips at 86400 s. A boundary without a crossing clips to the scan.
   A crossing carries direction, estimated time and a closed bracket.
   Its half-width bounds midpoint timing on the interpolant. It does
   not certify visibility throughout the bracket. Deduplicate a shared
   endpoint before combining adjacent batches.
4. Use `Access::look(site, t)` anywhere inside the arc, including at a refined
   edge. Both sightlines run **site to spacecraft** in km. Negate the
   inertial ray and divide by nonzero range for spacecraft pointing.
   At coincidence the elevation convention is 90° and direction is undefined.
   Range and elevation are geometric. No atmosphere, antenna, power or
   attitude model is implicit.

For anchor-run semantics use `Access::sample_windows`. The
[detector guide](../../packages/orbital_events/README.md#fixed-site-searches)
describes search limits and differences. Supplied EOP tables require
J2000 times, caller-owned leap rows and celestial pole data. The ground
timeline builder still prepares those tables. The J2 coast needs none.

## Direct station search

[station.rs](src/station.rs) uses Vallado verification cases 00005 and
08195, WGS-72 in improved mode. A Greenwich equatorial site at zero
height and zero mask sees nine and one windows respectively in the first
86400 UTC seconds. A third case, 04632, checks negative offsets.
The query grid never interpolates orbit anchors. It propagates at every
uncached trial, including off-grid bisection. Use the same Earth publication
for the GCRF view and for access. Its fixed EOP assumptions apply only to
these verification inputs.

Each text fixture starts with J2000 UTC seconds and femtoseconds, ground
initialization days, B*, eccentricity, argument of perigee, inclination,
mean anomaly, revolutions per day and ascending node (angles in degrees).
The second line gives the ground CIP table's TT limits, step, row-major
bias and support triples X, Y, s. The next three lines copy minutes and
ITRF and GCRF states from the [PyERFA fixture](../../packages/orbital_sgp4/test/fixtures/frames.json).
Check each component within 2×10⁻⁸ km and 2×10⁻⁹ km/s. For the day scans
the last line gives initial visibility and reference crossing offsets.
These come from scalar Elixir `Sgp4.state_at` in ITRF with the fixture EOP,
scanning x ≥ 6378.137 km every 60 s and bisecting changes to 1 µs.
The Rust scan checks directions and inclusion in 1 ms brackets. Neither
scan rules out a missed short excursion.
