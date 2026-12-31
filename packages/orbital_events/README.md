# orbital_events

Namespace `Orbital.Events`.

Event search and detection over trajectories: the event-detector contract, bounded scalar event search, detector-wide timing tolerance and the sampled-detector model-validation records.

## Main modules

- `Orbital.Events.EventSearch`
- `Orbital.Events.EventDetector` behaviour
- `Orbital.Events.EventTiming`
- `mix orbital.events.demo`

## Fixed-site searches

[The host library](../../crates/orbital_events_access/src/lib.rs) evaluates
continuous cubic-Hermite trajectories in coarse dirty CPU calls. Mix builds
the adapter with Rust 1.91 or later. The [standalone example](../../examples/access_windows_consumer/README.md)
uses a J2 coast and direct SGP4 queries. Rust `Access::grid` scans a closed
interval of a compatible position ephemeris. `ground_grid` and `sample_windows`
retain the anchor-specific ground and detector policies.

For direct Rust queries, [Anchors](../../crates/orbital_events_access/src/anchors.rs)
borrows EME2000 or GCRF rows and supplies positions and velocities.
Exact hits keep their original split time. A constant rotation binds
local seconds. Physical orientation binds the declared J2000 scale.
Direct interpolation uses the split gap. Sampled edge refinement uses
the difference of projected knot times.

- `Events.Products.access/2`, `visibility/2` and `access_many/3` scan a
  cadence grid, bisect sign changes and classify subintervals at midpoints.
  Each logical observation costs one source query and one function evaluation.
  Limits are 10,000 grid intervals, 128 iterations and 100,000 combined
  evaluations. A short pass can escape discovery. A midpoint revealing
  unbracketed crossings makes the product incomplete.
- `AccessWindows.detect/2` and `TargetVisibility.detect/2` group consecutive
  visible anchors, including equality. They refine on the original pair
  using Chandrupatla by default. Linear interpolation and the station's
  historical half-width bisection preserve their separate timing policies.
  A sampled tangency can give a zero-duration run. No anchor search resolves
  every crossing or detects excursions wholly inside an invisible pair.
- The scene callbacks in `search/5` use generic `EventSearch.run`. Dense
  ephemerides, graph transforms, unsupported time models and optional
  diagnostics retain their Elixir evaluators. Exceptional failures and
  incomplete searches replay the reference to retain full evidence.
  The public event scales remain TDB, TAI and UTC. Packed Earth rotation
  uses separate celestial and polar transforms, including EME2000 bias
  when applicable. Synthetic rotation uses the epoch's own scale.

Sampling and solver precision are independent, as described in
[NAIF Geometry Finder](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/gf.html)
and the maximum check interval and convergence threshold in
[Orekit ElevationDetector](https://test.orekit.org/site-orekit-development/apidocs/org/orekit/propagation/events/ElevationDetector.html).
For a circular 7000 km orbit at 0.0011 rad/s, the cubic position bound
r n⁴ h⁴ / 384 is about 2.67e-7 km at 10 s and 3.46e-4 km at 60 s.
Root brackets bound the interpolated model only.

## Workspace dependencies

`orbital_assurance`, `orbital_astro`

The allowed set is declared in `packages.exs` and checked by `mix orbital.packages`.

## Extension points

- Provides `:model_validation_providers`: `Orbital.Events.ValidationRecords`.

## Tests

```sh
tools/gate orbital_events
cd packages/orbital_events && mix test
```

### Eclipse windows

`Eclipses.detect/2` uses finite solar and occulter discs. Its default is Earth
and the analytic Sun. Pass prepared geocentric Sun and Moon position handles as
`sun: sun, moon: moon` for lunar shadow. Each result covers a union of outer
contacts and contains per-body intervals for any obscuration, umbra and antumbra.
`any_obscuration_duration_s` and `umbra_duration_s` measure unions across both
bodies. Antumbra contributes only to any obscuration. Event metadata records active
occulters and limits. Interior minimum searches can bracket nested contacts within a sample pair and grazing
outer contacts adjacent to a sampled minimum. Very long sample gaps can still hide multiple extrema.
Windows that extend outside the sampled span are clipped.

In the six-hour LEO benchmark, the first complete Earth eclipse began 3.937 s
earlier and ended 4.148 s later than the direction-only cylinder, extending any
obscuration by 8.085 s on the same trajectory and analytic Sun. On one Apple M1
scheduler, searching the six-hour arc at 10 s cadence took approximately 6 ms
(cylinder), 8 ms (conical Earth), and 13 ms (Earth and Moon). The corresponding
30-day GEO searches at 300 s cadence took 26, 42 and 69 ms. At 60 s cadence the 21.83 s August lunar totality was recovered
with both edges within 10 µs of Orekit. The verified daily campaign Sun table uses
linear Cartesian interpolation. Its three covered daily midpoints differed from
DE440s by 5688–5692 km, dominated by radial chord sag. At one-minute intervals
over the three days, the maximum direction difference was 0.0426 arcsec and the
maximum relative distance error was 3.87 × 10⁻⁵ (approximately the same relative
error in apparent solar radius). A prepared SPK Sun can be supplied for finer geometry.

## Window uncertainty

Use a covariance arc with retained DOP853 steps and its own trajectory. The following
example asks for events within three projected standard deviations of the mask.

```elixir
alias Orbital.Events.Events.Products

{:ok, %{windows: passes, near_misses: misses}} =
  Products.access(arc.trajectory,
    ground_station: station,
    earth_orientation: :synthetic,
    window_margins: [
      covariance: arc,
      k: 3,
      near_miss: {:sigma, 3},
      validity: [k: 2, max_nonlinearity: 0.1]
    ]
  )
```

The same option works for `Products.visibility/2`, `Products.eclipse/2` and
`Products.field_of_view/2`. The latter takes a target event source, an epoch-only
`pose_at` callback returning `{:ok, pointing}`, `boresight_body` and `half_angle_deg`.
It tests a point target against a circular cone. It assumes fixed pointing at each
epoch under perturbation and does not infer occultation.

For several stations, `Products.access_many(trajectory, stations, opts)` returns
a list of individual `Products.access/2` results in input order. Supply the
stations separately from the common options. Duplicate station IDs are allowed.
Continuous trajectories share scan states, and margin projections at exactly
equal epochs share a state and transition matrix. Each station retains its own
search evidence and error result.

Omit `near_miss` for an ordinary event list with nominal margins only. An implicit
covariance binding with margin sigmas also selects this mode. The legacy access and
visibility detectors accept only nominal margins. Without a covariance binding, the
products skip uncertainty analysis.

A band selects the separate report above. Use `{:margin, x}` for an absolute deficit
of at most x (degrees for elevation, dimensionless for cone and shadow functions)
or `{:sigma, n}` for at most n projected sigmas. Both include equality. The search
coalesces flat runs, checks coverage edges and refines local maxima bracketed by scan
samples. A constant profile has no isolated peak. The cadence can still hide extrema.
A positive peak between negative samples recovers a window with solved edges and
`metadata.recovered == :sub_cadence`, so the window list can grow. Windows are ordered
by start time. Misses are ordered by peak time, then Earth before Moon and outer
contact before umbra before antumbra.

Read `event.metadata.window_margins` or `miss.window_margins`. Eclipse windows use the
union of outer contacts. Individual `metadata.contacts` carry their own margins.
Each eclipse miss identifies its occulter and regime, including an umbra miss inside
an outer window. No joint probability across occulters is estimated.

### Interpreting the estimates

- **Peak.** The signed scalar g is positive inside. At a smooth maximum its time
  derivative vanishes, so the time shift contributes only at higher order to the
  peak value. The position gradient projects the propagated covariance at
  `peak.epoch_s` to `sigma`. Elevation and individual spherical shadow contacts
  use analytic gradients. Other scalars use central differences at two scales.
  Near a switch between inner contact branches, the same stencil checks for
  a cusp. Exact branch ties and zenith have no unique gradient. With z = `margin / sigma`, `existence_probability` is
  the standard normal CDF Φ(z). A positive nominal peak is `:assured` when z > k
  and `:uncertain` otherwise. Misses have tier `:near_miss`. Zero sigma gives a
  deterministic sign test. An undefined gradient or tied constraint has a status.
  A sigma band omits such misses because their projected sigma is unavailable.
  An absolute margin band retains qualifying misses with their status.
- **Edges.** Each physical crossing has `sigma_s` equal to scalar sigma divided by
  the absolute total time derivative, including moving geometry. The widened and
  inner intervals move each edge by k of its own sigmas. Clipped edges keep their
  coverage bound. Tangencies have a status and the inner interval can be empty.
- **Span.** The `:peak_common_mode` model adds one Gaussian offset δ of peak standard
  deviation to the whole local profile. Conditional on δ > −g_peak, solve g(t) = −δ
  at the 5th, 50th and 95th offset percentiles. The resulting durations are
  `p05_s`, `median_s` and `p95_s`. A sampled valley or coverage bound can clip
  a duration, indicated by `clipped`. For long assured windows this span is
  illustrative. Use the marginal edge sigmas for timing. The model omits edge
  cross-covariance and window splitting.
- **Validity.** Re-maximize the nonlinear constraint after displacing the state by
  ±kᵥ P∇g/σ at the peak and transporting the displacement with the dense state
  transition matrix. The largest absolute error relative to the two predicted
  peaks, divided by kᵥσ, is `eta`. The defaults above mark values over 0.1
  `:nonlinear`, otherwise `:valid`. Clipped peaks, zero sigma, ties, undefined
  gradients, competing comparable peaks and singular transitions are
  `:undetermined`. The check leaves the tier unchanged. It freezes process noise,
  assumes linear orbit propagation and probes only the sensitivity direction.
  Curvature in other directions can escape detection. Use `validity: false` to
  skip the check and receive an undetermined status.

The validity check fits a local parabola to each displaced scalar using shared
state and transition samples at the nominal peak and up to 0.25 s either side.
It evaluates the proposed vertex with the moving geometry. Both signs must have
negative curvature, a vertex within half the probe spacing and a nonnegative
gain matching the prediction within 1e-7 times kᵥσ. The check repeats both
maximizations over the full basin with safeguarded Brent interpolation if
either sign fails, η is within 1e-6 of the threshold, the arc contains a jump
or switch, or the displacement exceeds 1% of the position norm. A local fit
cannot exclude distant competing peaks hidden by the sampling cadence.

### Window costs and numerical agreement

From `packages/orbital_events`, run
`ERL_FLAGS="+S 1:1" mix run ../orbital_bench/dev/covariance.exs --windows`.
These are medians of three runs in microseconds on an eight-core arm64 host
with OTP 29 and Elixir 1.20. The trajectory spans six hours at 30 s cadence.
Off uses the plain trajectory. Dense uses the covariance trajectory without
margins. Margins includes nominal validity. Band adds near misses with validity
disabled. Checked enables both. The last row uses four separate calls.

| Product | Off | Dense | Margins | Band | Checked |
|---|---:|---:|---:|---:|---:|
| Access | 5068 | 4829 | 6514 | 5473 | 6492 |
| Eclipse | 4303 | 3888 | 7340 | 6325 | 8161 |
| Cone | 10188 | 10061 | 12583 | 11527 | 12647 |
| Four stations | 13480 | 13495 | 16794 | 15586 | 19621 |

In a paired run, checked access took 16.24 ms with `access_many/3` and 19.48 ms
with four calls. The benchmark's large 1 km and 1 km/s factor diagonals trigger
full searches on all eight interior eclipse peaks and all 16 station peaks.
The savings here come primarily from evaluating only the requested dense
columns and using the continuous ground search. On the smaller calibration seed
below, both signs used the local fit in all 16 smooth cases. The zenith control
used full searches. At z = 0, re-maximization per peak took 38 µs locally versus
243 µs with full searches for access, and 40 versus 203 µs for outer contact.

Against the previous finite-difference reports, the comparison tolerances are
1e-6 relative for nonzero peak and edge sigmas, 1e-8 absolute for probability
and 1e-6 absolute for η on the calibration cases. Analytic gradients remove
spatial differencing error. The largest probability change was 4.6e-9.
Span roots still use 1 µs tolerance at a fixed level. Changes in projected
sigma also shift that level, moving one 5725 s span by 78 µs. Near tangency
even small level changes can have a larger timing effect.

### Independent propagation evidence

The `window_probability` integration test draws 1,000 initial states from a correlated
factor per geometry, reusing draws across thresholds. It propagates each draw with
degree-two gravity and drag without an STM and independently maximizes and roots the
dense scalar. The nominal seed has 10 m position and 0.01 m/s velocity factor diagonals.
The near-zenith control scales both by 100. The eclipse cases use a constant tabulated
Sun. The table gives exact Clopper–Pearson probability bounds and order-statistic
median bounds with 99% family coverage by Bonferroni over 17 probabilities and
16 conditional medians. All 16 smooth cases pass both checks. The flagged control
falls outside its probability bounds. Its conditional median is excluded from
the 16 median checks because the linearization fails. Outer contact and umbra
have identical counts here because they share draws and their sensitivity
directions are nearly parallel, both radial from the shadow axis.

| Geometry | z | Exists / 1000 | Φ(z) | Probability bounds | η | Median s | Median bounds s |
|---|---:|---:|---:|---:|---:|---:|---:|
| Access | -2 | 21 | 0.0228 | 0.0083–0.0426 | 2.39e-05 | 1.237 | 0.811–2.172 |
| Access | -1 | 174 | 0.1587 | 0.1333–0.2207 | 2.39e-05 | 1.503 | 1.287–1.781 |
| Access | -0.5 | 332 | 0.3085 | 0.2794–0.3877 | 2.39e-05 | 1.690 | 1.480–1.935 |
| Access | 0 | 503 | 0.5000 | 0.4456–0.5604 | 2.39e-05 | 1.928 | 1.873–2.189 |
| Access | 0.5 | 695 | 0.6915 | 0.6403–0.7461 | 2.39e-05 | 2.224 | 2.107–2.484 |
| Access | 1 | 832 | 0.8413 | 0.7859–0.8721 | 2.39e-05 | 2.572 | 2.482–2.778 |
| Access | 2 | 964 | 0.9772 | 0.9378–0.9816 | 2.39e-05 | 3.345 | 3.256–3.491 |
| Outer contact | -1 | 163 | 0.1587 | 0.1235–0.2087 | 3.93e-05 | 8.376 | 7.657–11.185 |
| Outer contact | 0 | 492 | 0.5000 | 0.4347–0.5495 | 3.93e-05 | 10.748 | 9.862–11.845 |
| Outer contact | 1 | 832 | 0.8413 | 0.7859–0.8721 | 3.94e-05 | 14.336 | 13.396–15.075 |
| Umbra | -1 | 163 | 0.1587 | 0.1235–0.2087 | 3.92e-05 | 8.264 | 7.554–11.036 |
| Umbra | 0 | 492 | 0.5000 | 0.4347–0.5495 | 3.92e-05 | 10.605 | 9.731–11.688 |
| Umbra | 1 | 832 | 0.8413 | 0.7859–0.8721 | 3.92e-05 | 14.146 | 13.219–14.875 |
| Cone | -1 | 143 | 0.1587 | 0.1058–0.1867 | 6.5e-06 | 0.847 | 0.708–1.035 |
| Cone | 0 | 510 | 0.5000 | 0.4525–0.5673 | 6.5e-06 | 1.087 | 0.916–1.147 |
| Cone | 1 | 838 | 0.8413 | 0.7924–0.8774 | 6.5e-06 | 1.450 | 1.385–1.539 |
| Zenith control | -1 | 112 | 0.1587 | 0.0791–0.1520 | 0.684 | 0.285 | — |

## Preparing event functions

`EventSearch.run/3` prepares each function once before sampling. An optional
`Function.prepare` field accepts a callback that receives the source `frame`,
the `starts_at` and `ends_at` epochs of the searched cells clipped to source
coverage, and their grid sample count (`samples`). It returns
`{:ok, specialized_function}` or `{:error, reason}`. Only the scalar evaluator
and any enabled batch evaluator change. Thresholds and composed conditions
forward preparation to their children. Central differences include their
derivative step on both sides, within the differentiation source.

For work that continues after a search, `EventSearch.prepare(source, functions, opts)`
returns `{:ok, prepared_functions, window}` using the same controls. Pass these
functions to `run/3` and reuse them within that window. An empty search skips
preparation and returns a nil window. Start each new search from the original
functions.

## Environment thresholds

`Orbital.Events.EventDetectors.Thresholds.environment/4` shifts an unconditioned
`EventSearch.Function` by a threshold in the function's units. It preserves
the scalar and batch paths and records provider assumptions. A bracket may
contain a discontinuous threshold transition. See the
[radiation example](../orbital_radiation/README.md#high-flux-windows).

## Optical crosslinks

`Orbital.Events.Crosslink` computes simultaneous inertial geometry, constraint
windows and acquisition for one pair. The catalog exposes
`EventDetectors.Crosslink.line_of_sight/5`, `constraint/6` and `usable/5`
for scalar EventSearch runs. Each takes an id, secondary Source, model,
environment and search options including `value_tolerance:`. Insert the
constraint atom before options for `constraint/6`. Scalar events describe
geometric edges before acquisition. Both paths use the same Rust kernel
(Rust 1.91 or later).

From the package directory, the following example uses two analytic orbits.
[CrosslinkExample.sky/2](dev/crosslink_support.exs) prepares a nominal
EarthOrientation.Timeline, takes row three of each EME2000 to ITRF rotation
and pairs it with AnalyticSun and AnalyticMoon positions at TDB seconds
from J2000. Supply your own orientation, states and ephemerides on matching
axes, origin, time scale and time origin. Scalar searches use absolute epoch
seconds. Packed scans can also use elapsed seconds.

```elixir
Code.require_file("dev/crosslink_support.exs")
alias Orbital.Events.Crosslink, as: C
alias CrosslinkExample, as: E

sky = E.sky(1, 600)
a = E.track(E.orbit(0, 0))
b = E.track(E.orbit(1.2, 0.2))
terminal = [kind: :az_el, mount: {1, 0, 0, 0}, attitude: :rtn,
            keyhole: 0.02, rates: {0.02, 0.02}, sun: 0.25, limb: 0.04]
model = C.new!(height: 80, left: terminal, right: terminal)
pass = C.scan(model, a, b, sky, acquisition_s: 5, merge_gap_s: 2,
              columns: [:time_s, :range_km, :a_sun_rad, :paa_rad])
{pass.windows, C.at(pass, 0)}
```

### Data and timing

* All packed numbers are native-endian f64. `C.track(rows, accelerations, poses)`
  takes Trajectory.Rows (time, x, y, z, vx, vy, vz), optional triples of
  inertial acceleration and optional ten-component pose rows (Hamilton
  body-to-inertial quaternion wxyz, angular velocity and angular acceleration
  in body axes). Units are km, s and radians throughout. Use `C.pack/1` on a
  list of tuples. The two tracks share strictly increasing times. Use
  `C.sample/4` on single-row tracks for margins and geometry.
* `C.environment(start, step, [{pole, sun, moon}, ...])` takes a unit pole
  and geocentric positions in km. One row is constant. Otherwise cover the
  span with uniform knots. The kernel normalizes a linear pole interpolant
  and uses four-point cubic interpolation of positions (lower degree with
  fewer knots). At 144 midpoints of a 600 s table in the example day,
  Sun and Moon separation differences from direct evaluation were below
  3e-14 rad and clearance differences below 1e-10 km. These are interpolation
  checks, independent of provider accuracy.
* `columns:` defaults to an empty list. Select atoms from `C.columns/0` or
  use `:all`. The result has a column-name manifest, row count and map of
  binaries. Each row represents the input grid, including outages. `C.at/2`
  decodes by zero-based index and maps the missing sentinel −1e300 to nil.
  A and B correspond to left and right. The optional `blocked` flag is 1
  inside Earth, where negative `clearance_km` is a sign proxy only.
* Sun, Moon and illuminated Earth columns work without a terminal declaration.
  Requesting one does not enable other exclusions or body calculations.
* `C.fleet(model, tracks_by_id, sky, columns: keys, concurrency: 8)` streams
  nonempty `{{a, b}, scan}` pairs in sorted order. Each track has the same
  strictly increasing grid. Pass `pairs: [{a, b}, ...]` to restrict scanning
  before bounds preparation. Reversed and repeated entries select one pair
  with the lower id first. Other tracks are ignored. Time and both directed
  light times are included. With `defer: true`, the scan instead supplies
  packed start/end pairs and a gather function for a chronological subset.
  See the [network example](../orbital_contacts/README.md#network).
  Only window samples and their interpolation brackets are retained. Apply
  acquisition when assigning terminals, since the fleet scan charges none.
  Each block (default 10 rows) bounds displacement from its middle sample.
  Range can change by at most the sum of the radii, and the nearest segment
  point by at most the larger radius at fixed segment fraction. Rejected
  blocks therefore contain no passing grid row. Padding the rest by one
  sample preserves the dense scan's transition brackets and cadence limits.
* Windows contain geometric start/end seconds, binding lists (`[:span]` at
  clipped span edges), status and usable start. A gap strictly shorter than
  `merge_gap_s` after acquisition retains lock. Outages remain between
  separate intervals. Otherwise the next interval pays `reacquisition_s`
  (defaults to `acquisition_s`). Initial acquisition must complete within
  one interval. `:too_short` has no usable start. Policy times default to zero.
* Scans bisect sign changes with cubic Hermite position/velocity, linear
  acceleration and rate interpolation and sign-aligned normalized quaternion
  interpolation. The default time tolerance is 1 µs. A grid can miss multiple
  crossings, tangencies and short violations between samples. Choose cadence
  for the fastest motion and check convergence. Chunks overlap by one row
  (`chunk_steps: 8640`), with optional ordered parallelism (`concurrency: 1`
  by default). For many pairs share packed tracks across tasks.

### Geometry and limits

The default surface uses WGS84 radii. Set `a` and `b` for another oblate
surface (0.9a ≤ b ≤ a). The line projects onto a silhouette ellipse normal
to the link. Its nearest normal lifts to the supporting point on the body.
Clamp to the segment and subtract `height` (default 0 km, nil disables).
Inside Earth a scaled-radius proxy joins continuously at zero. Endpoints
must be outside the body and distinct. Optional `minimum` and `maximum`
bound range. Scalar `margins` retain native units. The composite divides by 1000 km for
lengths, 0.0001 rad for point-ahead, 1 rad for other angles, 0.01 rad/s
for rates and 0.001 rad/s² for accelerations. Override these positive
scales with e.g. `scales: [line_of_sight: 80]`. The smallest dimensionless
margin governs, with ties within 1e-12. Scalar root bindings approximate
the limiting constraint at the returned time. Packed edge lists instead
record every margin changing sign across the final time bracket.
See `C.constraints/0` for names.

For A to B, let u point to B, ρ be range and c be 299792.458 km/s.
Range rate is u·(vB−vA). At transmit epoch, one-way light time is
ρ/(c−u·vB) and the classical frequency ratio is (c−u·vB)/(c−u·vA).
Reverse the ray and exchange ends for B to A. These are first-order models.
Relativistic clock and gravitational corrections are of order 1e-9 or
less for ordinary bound Earth orbits. Multiply the ratio minus one by
the optical carrier frequency for a shift in Hz.

Transmit minus apparent beacon direction in the moving terminal is twice
the transverse relative velocity divided by c. Both endpoint velocities
enter through flight time and aberration. The mount-frame vector reverses
before rotation at B. Terms quadratic in v/c and acceleration during
flight are omitted. Counter-moving circular GEO and LEO speeds of 3.075
and 7.45 km/s give 70.2 µrad at radial alignment, consistent with the
[reported GEO–LEO envelope, p. 3](https://www.esa.int/esapub/bulletin/bullet96/NIELSEN.pdf#page=3).
The simultaneous tracking ray omits light-time displacement and refraction.

Each terminal supplies `mount` (body to mount), `attitude` (either
`{:inertial, q}`, `:sampled`, `:rtn` or CCSDS `:lvlh`) and `kind`.
A `:fixed` terminal requires a +X cone half-angle. An `:az_el` terminal
requires a positive keyhole half-angle about ±Z. Azimuth runs from +X
toward +Y, elevation toward +Z. Choose `cone` or `field` and optionally
`travel`. Both boxes use {wrapped azimuth centre, half-width, minimum
elevation, maximum elevation}. No cable history or flip branches.
`rates` and `accelerations` are absolute {azimuth, elevation} limits.
At a pole azimuth and derivatives are unavailable. Derivatives include
frame rotation and angular acceleration. Orbital frames assume two-body
motion. Compose fixed orbital-frame offsets into the mount rotation. Cartesian acceleration defaults to central gravity with
`mu: 398600.4418` km³/s². Neglected oblateness can contribute roughly
3e-5 km/s² per LEO endpoint, with larger angular sensitivity near keyholes
and at small range. Supply accelerations and poses for perturbed trajectories.

`paa` caps point-ahead separately. `sun` and `moon` exclude body centres
from each receiver, including parallax and regardless of phase or occultation.
`limb` excludes the nearest visible sunlit surface on a sphere of radius
a + `bright` (default extra height 0 km). Receivers must be outside this
sphere. The kernel checks the lit limb and visible terminator, with zero
distance inside the bright region. No twilight is modeled. In darkness the
constraint passes and the angles are absent. A continuous illumination
margin handles first light. Use `a_sunlit_earth_rad` for the surface and
`a_limb_rad` for the illuminated arc alone (likewise B). The latter can
overstate clearance by over 40° in the example constellation.

Run `mix run dev/crosslink_bench.exs` for the year and fleet timings,
`mix run dev/crosslink_accuracy.exs` for table errors and
`mix run dev/crosslink_limb.exs` for the independent surface sweep.

The [independent timing check](dev/orekit/README.md) includes the reference
crossing times, regeneration harness and comparison command.

### Optical station geometry

Use `Crosslink.ground(mask_rad, maximum: max_range_km)` for a geodetic up
cone. The optional maximum should bound all desired passes and enables
block screening. Prepare each `Crosslink.station(topocentric, times, rotations)`
with `Orbital.Astro.Topocentric.prepare(site, body)`, native f64 analysis
seconds and matching packed `FrameTransform.rotations` from ITRF to the
satellite frame. Share rotations across sites. Velocity and acceleration
use nominal Earth spin and omit LOD changes and rates of polar motion,
precession and nutation.

`Crosslink.gateways(model, satellite_tracks, station_tracks, sky, opts)`
uses the fleet options and all satellite × station pairs. The station is
always B. Request `:elevation_rad`, `:azimuth_rad` (clockwise from north,
missing on the vertical), and `:sun_elevation_rad` as needed. The station
mount axes are up, east and north. Ellipsoid clearance and the station's
Earth limb products are unavailable. Use a positive elevation mask and a
fine enough grid to bracket each pass. See the
[ground budget](../orbital_link/README.md) for the atmospheric domain.
