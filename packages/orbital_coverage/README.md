# Grid coverage and revisit

Use `Orbital.Coverage.run!/2` to compare geometric opportunities for nadir
sensors. A cell counts when any member can see its centre. All targets
are independent. This is an optimistic design study with no allocation,
slew, dwell, weather, terrain, refraction, eclipse or power model.

The host kernel binds each [reference arc](../../docs/rust.md#orbit-queries)
to elapsed seconds and EME2000. Observation frames keep their own 10 s
cadence. Rectangular sensors use velocity for alignment. Circular sensors
need only position. An overflowing orbit query fails the batch as an
invalid argument, including failures inside a preflighted time range.

## Run a study

Build the optional kernel with Rust 1.91 or newer. From this package run
`native/coverage/build`, then `iex -S mix`. The default load path is the
build output. To use a separately installed library, first call
`Orbital.Coverage.Native.load!(absolute_path_without_extension)`.

```elixir
design = %{"shells" => [
  %{"id" => "a", "type" => "walker_delta", "altitude_km" => 550,
    "inclination_deg" => 53, "total" => 24, "planes" => 3,
    "phasing" => 1, "raan_deg" => 0, "phase_deg" => 0}
]}
report = Orbital.Coverage.run!(design,
  epoch_s: 820497600, duration_s: 86400,
  grid: %{"resolution_deg" => 2, "region" => %{"band" => [-30, 30]}},
  sensor: %{"half_angle_deg" => 30, "min_elevation_deg" => 10},
  step_s: 5, output_step_s: 60)
report["aggregates"]["response_mean_s"]
File.write!("coverage.json", Orbital.Artifact.Encoding.canonical_json(report))
```

The required epoch is UTC seconds from J2000. Use a continuous span of
0.01 s to 31 days within the UTC and Sun tables, allowing one extra
ten-second frame knot. Leap-second crossings are rejected. Supply a
[constellation design](../orbital_mission_analysis/docs/mission_planning/fleet_day_designs.md)
with Walker delta, Walker star or explicit planes. Each plane may use
its own altitude, inclination or Sun-synchronous target, node and phase
list. Optional `size` selects a ranked prefix after removing missing slots.
Report inputs include the resolved nominal design, its expansion digest,
class calibrations and the ordered state digest of the selected prefix. Alternatively supply a list of
maps with `"position_km"` and `"velocity_km_s"` three-element arrays at
the epoch in Earth-centred J2000 axes. Each gets its own arc. Use closed
orbits with osculating perigee altitude at least 150 km above the equatorial
radius and apogee radius at most 50,000 km. The ten-second J2 model is for
design comparisons. Its accuracy for eccentric orbits is unverified.

## Grid and footprint

* `%{"resolution_deg" => 1}` covers the globe. Choose 0.25–90 degrees.
  For n = round(180 / resolution) authalic latitude rings, ring i from
  zero gets round(2n sin(π(i + ½)/n)) equal longitude bins, starting
  at −180°. With N bins overall and k bins south of an edge, place the
  edge at sin β = −1 + 2k/N. Each cell has exactly 1/N of the WGS 84
  surface area. Invert the ellipsoid's authalic latitude at the angular
  midpoint of each ring to obtain the geodetic centre. Height is zero.
* Set `"region"` to `"global"` (default), an inclusive geodetic band as
  above, or e.g. `%{"polygon" => [[10,170],[10,-170],[-10,180]]}`.
  Supply a simple polygon without repeating its first vertex. Edges are
  short great-circle arcs on the authalic sphere. All vertices must be
  in the open hemisphere centred on their mean unit-vector direction.
  Gnomonic projection makes the edges straight and excludes the antipode.
  Only centres inside or on the boundary count. Included area counts
  whole cells, so refine the grid near thin regions. Empty grids fail.
* `%{"points" => [[0, 0], [51, -1, 3]]}` gives geodetic latitude,
  east longitude in degrees and an optional positive relative weight
  (default 1). Included area is null. Points are sorted by latitude,
  longitude and weight. Rings follow the same south-to-north order.

The cone uses `"half_angle_deg"` up to 90°. For a rectangle use
`%{"along_deg" => 15, "across_deg" => 30, "max_off_nadir_deg" => 32}`.
The first two are half-angles below 90° in the along- and cross-track
planes. The optional cone clips corners. All half-angles are at least
0.000001°. The local frame has z along geocentric nadir, x along inertial
velocity projected perpendicular to z, and y = z × x. There is no yaw
steering. To approximate the field of regard of a steerable imager,
use its maximum off-nadir angle as the cone half-angle and copy its
target limits. A target-centred camera's whole-frame limb and image
quality requirements can further restrict these opportunities.

Either sensor accepts inclusive `min_elevation_deg` (0–90°, default 0,
relative to the geodetic horizon), positive `max_range_km`, and
`min_sun_deg` / `max_sun_deg` (−90° to 90°). Use a minimum of zero
for daylight or maximum of −6° for civil darkness. Solar elevation
uses the geometric geocentric Sun direction and geodetic up.

## Read the report

`grid_coverage.v1` records inputs, model identities, design and ordered
initial-state digests, and a SHA-256 digest over the canonical report
before adding `sha256`. The default `cells` columns contain coordinates,
weight (km² for grids), a `never_covered` flag and the metrics below.
Use `cells: false` for summaries alone. Set `intervals: true` on small
runs to retain each cell's sorted closed [start, end] pairs in elapsed
seconds. Retaining intervals costs memory proportional to the result.

For duration T, merge overlapping and touching access intervals across
members after applying all constraints. Count each resulting interval
once. Multiply fractions by 100 for percentages.

| Field | Definition |
|---|---|
| coverage_fraction | Total merged duration divided by T |
| accesses, access_mean_s, access_max_s | Count, arithmetic mean and longest merged duration. Durations are null without access. |
| revisit_mean_s, revisit_max_s | Mean and longest **interior** gaps between successive intervals. Both are null with fewer than two intervals. |
| leading_gap_s, trailing_gap_s | Uncovered time at the start and end |
| max_gap_s, response_max_s | Largest gap including clipped edge gaps |
| time_average_gap_s | Sum of squared gap lengths divided by T |
| response_mean_s | Half the time-average gap |

A request uniform in time waits zero in coverage. In a gap of length g
it waits g/2 on average. The trailing gap is censored at the study end,
so its contribution is a lower bound. A never-covered cell has one gap T,
both edge descriptors T, and mean response T/2. These follow the static
[response](https://help.agi.com/stk/Content/cov/fom-11.htm) and
[time-average gap](https://help.agi.com/stk/Content/cov/fom-10.htm)
conventions. The [revisit reference](https://help.agi.com/stk/Content/cov/fom-05.htm)
also describes all-gap statistics. Here revisit specifically excludes
edge gaps to distinguish observed repeats from censored waits.

`aggregates` and each nonempty geodetic latitude band give counts,
weights, never-covered totals and per-metric min, max, weighted mean and
weighted p50/p90/p95 (first value reaching the cumulative share).
Undefined values contribute only to null counts and weights. Bands start
at −90°, include their lower boundary, and include the north pole in
the last band. `band_width_deg` defaults to 10 (integer 1–180).
`coverage_vs_time` gives instantaneous and cumulative ever-covered
weight fractions. Global and band series use the global `elapsed_s` axis,
from zero every `output_step_s` (default 60, minimum 0.1), appending T.
Both endpoints count, and cumulative coverage begins at first entry.
Limit output to a million steps and two million band-steps.

## Accuracy and cost

The [shared reference arc](../orbital_astro/lib/orbital/astro/constellation/reference_arc.ex)
uses ten-second RK4 knots, cubic Hermite interpolation at elapsed time
plus phase delay and rotation about inertial Z by the node corrected
for drift during that delay. The rectangular frame uses the derivative
of the interpolant. Nominal IAU 2006/2000A rotations are updated by the
Earth rotation angle increment between knots. At 216 substep checks
over a day the maximum ground displacement against the full timeline
was 0.53 mm or less. The analytic Sun uses UTC converted to TDB and
linear interpolation of inertial directions between knots.

At each discovery sample the kernel bounds the field by a cone and an
inscribed-sphere intersection or conservative horizon. It queries the
geocentric latitude rings and longitude windows, then tests the full
predicate. Workers own contiguous cell ranges (default 4, range 1–64).
Explicit points use one partition for reproducible weight sums. Each
worker merges intervals in time chunks, carrying open spans forward.

**Short passes and gaps can be missed.** A sampled change per member
brackets a crossing. Secant then quadratic interpolation with bisection
fallback narrows it to `tolerance_s` (default 0.001, minimum 0.000001,
at most the discovery step). This is a bracket on the interpolated
model. Multiple crossings within one step can be lost. Reduce `step_s`
(default 10, range 0.01–3600) and check convergence. A test with a
0.8° cone misses a sub-four-second pass at 10 s and recovers it at 1 s.
On the 100-member case below, changing 10 s to 1 s moved mean coverage
from 6.56915% to 6.56980%, mean accesses from 73.516 to 73.635 and
mean response from 8706.03 to 8704.46 s. Individual cells can change more.

Run `tools/test orbital_coverage --only-changed --jobs 1 -- --include integration`
from the repository root. Independent one-second J2 propagation, full
rotations and scalar geometry on 50 points check one day, a 24-member
Walker over six hours and a daylight rectangle over three hours.
Independent bisection from the preceding state recomputes the orbit,
rotation and Sun at each probe to a 10 µs bracket. Maximum differences
over 1,404 endpoints were 0.464, 0.505 and 0.435 ms respectively, with
no exclusions. The fixtures allow 0.002 s per edge, 0.004 s per duration
or gap, and 0.004 × (accesses + 1) / T in coverage fraction.
For time-average gap the difference of squares gives at most 0.008 s
since each set of gaps sums to at most T. Mean response allows 0.004 s.
Counts agree exactly. At the J2000 equator a 7,000 km circular orbit
with J2 angular speed ω gives duration 2λ/(ω − ωEarth) for footprint
central half-angle λ, and gap 2π/(ω − ωEarth) minus duration. Both
residuals were below 0.5 ms. The polar entry repeat differed from the
calibrated nodal period by less than 1 ms.

From the package directory run `mix run dev/coverage.exs 0.642 500 1 refined`.
Arguments are resolution, members, days, mode and optional discovery step.
Use `2.03 100 1 refined` for the small case. The driver also accepts
`sampled` to measure midpoint-only transitions. Each run uses a 550 km,
53° Walker delta, 30° cone and four workers. Wall seconds include report
hashing and all columns, excluding build and VM startup. Process CPU
and peak RSS include startup. Measurements on an M1 Pro at 10 s follow.

| Cells × members × days | Mode | Wall s | CPU s | RSS MB | ns/cell-member-day | ns/member-sample |
|---|---|---:|---:|---:|---:|---:|
| 10,084 × 100 × 1 | midpoint | 0.398 | 1.81 | 255 | 395 | 461 |
| 10,084 × 100 × 1 | refined | 0.505 | 2.20 | 247 | 501 | 585 |
| 99,834 × 500 × 1 | midpoint | 4.432 | 12.36 | 899 | 89 | 1026 |
| 99,834 × 500 × 1 | refined | 9.634 | 30.50 | 902 | 193 | 2230 |
| 99,834 × 500 × 3 | midpoint | 9.728 | 31.65 | 925 | 65 | 751 |
| 99,834 × 500 × 3 | refined | 25.268 | 85.90 | 917 | 169 | 1950 |

Member-samples count the requested grid including endpoints once.
Driver counts are candidate visits, hits, transitions and additional
root evaluations. Visits include repeated chunk boundaries. The large
one-day run examined 300.48 million candidates, saw 283.86 million hits
and refined 73.78 million transitions with 3.03 evaluations each. Its
9.63 s split into 0.29 s preparation, 7.72 s scanning, 1.10 s reduction
and 0.53 s hashing. Wider fields increase work and interval storage.
