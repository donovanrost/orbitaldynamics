# orbital_events

Namespace `Orbital.Events`.

Event search and detection over trajectories: the event-detector contract, bounded scalar event search, detector-wide timing tolerance and the sampled-detector model-validation records.

## Main modules

- `Orbital.Events.EventSearch`
- `Orbital.Events.EventDetector` behaviour
- `Orbital.Events.EventTiming`
- `mix orbital.events.demo`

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
