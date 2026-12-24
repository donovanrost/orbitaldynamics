# Acquisition, tracking and activity transitions

The optional attitude-planning path adds explicit body orientation and angular
motion assumptions to the existing mission-independent planner. It answers whether
the sampled required pointing profile and a constructed transition path satisfy
declared rate, acceleration and settling limits. This is a kinematic analysis,
not achieved attitude, actuator simulation, or validation for Reflect Orbital.

## Run

```sh
mix orbital.mission.attitude --study priv/studies/illumination_attitude.json --output-dir tmp/illumination_attitude
mix test test/orbital_dynamics/mission_analysis/attitude
```

Open `tmp/illumination_attitude/README.md` for selected activities, sampled tracking
rates/accelerations, acquisition and transition times, and rejection summaries.
`report.json` preserves the complete mission/study inputs, profile quaternions,
angular velocity/acceleration, tested-start decisions and constructed motion phases.
It remains an experimental `mission_analysis.v1` analysis report, not a command
sequence, approved mission plan, or new registered campaign artifact.

The example uses a synthetic two-request illumination mission in
`priv/studies/reference_attitude.json`. Its controller limits—2°/s rate, 0.2°/s²
acceleration and 2 seconds of settling—are invented reference assumptions. They
are not Reflect spacecraft specifications. Existing mission and trade/resolution
commands retain their original policies unless attitude planning is explicitly
enabled.

## Planning around angular exclusions

Set `"keep_out_detours": true` on an asset in `attitude.assets` to plan around
all its [angular path rules](path_constraints.md#angular-detours). A nonempty
list of distinct angular rule IDs selects a subset. Omit the field to keep
the ordinary eigenaxis construction. The fleet-day benchmark accepts
`--keep-out-detours` and prepares the position bounds for all assets.

The planner tries a detour only after the direct kinematics fit and a cone
violation is established. A departure stays anchored to its destination.
A terminal return or an arrival at park stays anchored to the start of the
maneuver. Extra slew time shortens the adjacent dwell. Mode switches and
minimum dwell times are preserved. The planner repairs park legs in order,
then retries once in place if a blocked park route cannot be repaired.
Saved commands keep their original clocks. Wheel prediction and resource
replay use the assembled phases.

Read `attitude_planning.keep_out_summary` for detoured and deferred counts,
park fallbacks, sorted changes in required seconds and the minimum certified
clearance in degrees. Retained refusal counts cover the incoming and outgoing
attempts present in the report. Compact runs may discard attempts. Budget
stage counters include retries and replay, so their totals can be larger.
Timing observations stay outside deterministic plan data.

## Standby between bookings

A study can declare a fixed parking quaternion and a wait policy. When both
maneuvers, their settling and switch windows, and the minimum dwell fit,
the spacecraft returns to park after a service and departs from park for
the next one. Closely spaced services can share a sortie. The planner then
checks their direct transition, including any stopped wait, in the actual
attitude and mode. A saved command retains its original phase clock.

For the [fleet-day designs](fleet_day_designs.md), compact reference planning
with `idle_battery_bounds: true` also enables `standby_bounds`. Set
`standby_bounds: false` to check every proposed wait and replay the same
battery policy from the initial charge. This switch leaves the selected
candidates, motion policy and final checks unchanged.

### What the path certificate covers

For each spacecraft the reference planner tests the parked pose over the
whole horizon. A position enclosure with centre **c** and radius *d* covers
a quarter of an integration anchor interval. If a ray from an enclosed
position intersects Earth, a parallel ray from **c** intersects a sphere of
radius *R + d*. Subtracting the angular radius of this larger sphere from
the angle to nadir gives a lower clearance bound. The planner requires
continuous coverage and a strictly positive margin after numerical padding.
It bounds the Sun angle using the environment provider's direction rate.
The reflector check confirms the declared optical block.

Only a stationary hold at this pose in the certified mode may skip interior
samples. Both endpoints are evaluated in the hold mode. Adjacent phases
are checked in their own modes, including reflecting switch windows. A
missing enclosure, unrecognised rule or different pose keeps the ordinary
sampling grid for that particular wait.

### Independent idle horizon check

In compact reference replay with refined screening and limb intervals,
`idle_horizon_bounds` defaults to true. Set it to false, or pass
`--no-idle-horizon-bounds` to the attitude task or fleet benchmarks,
to replay the original grid. The switch is independent of proposal-time
`standby_bounds` and resource-time `idle_battery_bounds`.

For an unbooked spacecraft the final check builds a fresh enclosure from
the terminal plan. A stationary settle and hold can share one proof if
they have the same attitude and mode. The proof requires continuous
trajectory and environment coverage, a strict lower bound on limb
clearance and support for every other rule. For explicitly blocked optics
the reflected-beam result depends only on the mode after frame validation.
The verifier checks that assumption once for the interior. It still
evaluates the moving prefix, phase boundaries and endpoints at each
cadence. Unsupported inputs or inconclusive bounds keep sampled replay.
An exhausted sample budget remains unknown even if a proof would skip
most of the grid.

Under `horizon_coverage.assets`, each eligible asset's
`terminal_path_evidence.idle_horizon_certificate` records the interval,
pose, mode, anchor spacing, cell count and per-rule bounds. For a level
with `coverage: "sampled_and_certified"`, add `certified_skip_count` to
`tested_sample_count` to recover the original mesh size.
`largest_tested_interval_s` measures the gap between actual samples.
See the [full-day comparison](refined_fleet_scaling.md#stationary-idle-horizon-verification).

### Batched sampled replay

Compact reference runs with `refined_screen: true`, `include_samples: false` and
`limb_intervals: true` can select `path_kernel: :native`. First build and load
the [platform library](../../README.md#native-replay).
An explicit native request fails if the library is missing. Set
`path_kernel: :reference` for the same chunks and accounting using Elixir.
For every uncached tick up to the first issue, this control calls the original
sampler, `evaluate/4` for unproved rules and phase admission for proven
ones. Both engines use the same compact grid cache. Only the runner
reconstructs evidence.
Omitting the option keeps ordinary per-sample dispatch.

The accelerated case is a fixed, zero-rate mode section with at least
32 interior ticks, one body-limb rule, and at most one additional unproved
rule. Its optional `hold_verdict/3` callback can prove the mode, request
replay at the first unskipped tick or decline batching. Missing callbacks
keep scalar replay. Any Sun or inertial rules must already have a
supported continuous phase proof. A lunar rule requires a separate
whole-hold clearance proof before either batch engine can run. An
inconclusive lunar bound keeps scalar replay. Blocked and unknown modes retain their
per-tick semantics. The runner checks the actual phase owner and handles
both endpoints in Elixir, including a right endpoint owned by the next
phase. Tracking, reflecting optics, custom rules, saved phase clocks and
nonuniform anchors use the scalar evaluator.

The sampler must be the same one that owns the original Earth J2 anchors.
The fast mesh uses exact quarter-second multiples from 0.25 to 5 seconds
and uniformly spaced anchors from 5 to 60 seconds. At each uncached epoch
the worker starts from the preceding anchor, evaluates the position part
of the same RK4 step, checks the state domain and computes both angular
margins. No interior epoch is omitted. The body-limb angle needs no Earth
rotation. Both evaluators validate the state and can omit the environment
lookup only when the provider guarantees the entire requested span.
The campaign provider admits its validated Sun and Bulletin B table after
preparing the celestial pole timeline. Other providers without this
guarantee and epochs outside coverage retain their ordinary error paths.

A limb margin within 1e−10 degrees of zero or a radius within 1e−8 km of
the surface triggers scalar review. These empirical bands affect only
replay. Both engines stop at the first flag. Elixir checks that tick
against the original thresholds, reconstructs any proof-backed rows and
continues in scalar mode if the flag clears. Only Elixir produces retained
samples and witnesses.

A charge covers one uncached rule decision. The guard and scalar review
of that rule at the flagged epoch share one charge. Other rules needed
for the witness pay separately on a miss. On nested grids both engines
skip coincident ticks in the previous supported range. Each asset keeps
one such range, including across adjacent outgoing and incoming checks of
the same hold. Reuse requires matching sampler, backend, orientation, mode,
origin and unproved rules within the same prepared runtime. Each section
must independently establish eligibility and its own phase proofs.
Every retained decision consumes a cache slot. Rotation and asset release
discard the range. Scalar replay can retain other individual rows, so
counts can still differ.

Local workers, including speculative retries, reserve chunks of up to
512 ticks before entering either engine. Chunks start at 64 ticks and
shrink to fit the local path, shared path and mission limits. If no full
tick fits, the scalar visitor handles the remainder one rule at a time.
After a flag only the unstarted suffix is returned. A worker lost before
settlement forfeits its reservation. Other workers can therefore encounter
a full budget while a chunk is in flight. Use one worker for reproducible
admission near a limit. Local trial budgets and distributed leases retain
scalar dispatch.

### Moving limb certificates

In compact reference replay, set `refined_screen: true`, `include_samples: false`,
`limb_intervals: true` and `moving_limb: true`. The screen supplies closed
quarter-anchor spacecraft position balls tied to the actual J2 sampler and
scene. Each ball bounds an interval of the generated motion on its original
clock. A missing ball, an unsupported motion or a gap in coverage leaves
that part of the phase on the requested sample grid.

The `body_limb` rule uses the central body's equatorial-radius sphere.
For Earth this sphere contains the reference ellipsoid, so a minimum
clearance from the sphere is conservative for ellipsoid avoidance.
The model excludes terrain, atmosphere and refraction. Use the minimum
angle to specify an angular margin.

#### Lunar exclusion

For a 10° keep-out angle from the edge of the Moon, use this angular
rule configuration.

```json
{
  "body_axis": [1, 0, 0],
  "reference": {"kind": "moon_limb"},
  "minimum_angle_deg": 10,
  "maximum_angle_deg": 180
}
```

Prepare a local SPK over the study interval. Here `first` and `last` are
`Orbital.Foundation.Epoch` values and `scene` is an Earth-centred EME2000
scene. The reference attitude planner accepts the same prepared handle
as the `moon: moon` option.

```elixir
alias Orbital.Astro.{Environment.Ephemeris, SphericalScene}

{:ok, kernel} = Ephemeris.load(path)
{:ok, moon} = Ephemeris.prepare(kernel, :moon, :earth, {first, last},
  axes: :eci_j2000, outputs: :position)
scene = SphericalScene.with_moon!(scene, moon)
```

A lunar rule requires an attached source. The rule subtracts the spacecraft
position from the geometric Earth-to-Moon vector before computing the
direction and semi-diameter. The lunar radius is 1,737.4 km. Earth occultation
does not switch off the rule. Positions follow the
[NAIF geometric state convention](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/cspice/spkgeo_c.html)
without light time or stellar aberration. The Sun rule continues to use
the provider's geocentric direction. No kernel is fetched at runtime.

`Orbital.Astro.Environment.Moon.enclosure/3` converts both endpoints to TDB.
For each [SPK type 2 or 3](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/req/spk.html)
position polynomial, the derivative of the degree-*k* Chebyshev basis is
bounded by *k²* on [−1, 1]. This follows from the [Chebyshev derivative](https://dlmf.nist.gov/18.9.E21)
and the [sine representation](https://dlmf.nist.gov/18.5.E2), since
`|sin(kθ)| ≤ k |sin θ|`. The sum of *k²* times the absolute position
coefficients divided by the record's time radius bounds speed. The solver
adds the contributions along the selected chain, multiplies by the larger
half-span and includes a rounding allowance around the midpoint position.
This bounds the supplied interpolant only. Ephemeris error is excluded.
Independent type 3 velocity coefficients
are unused. Intervals crossing a record, chain or UTC leap-second boundary
fall back to sampling. A missing position at a required sample is an error.

#### Deciding a sweep

`Orbital.MissionAnalysis.Path.Clearance.sweep/5` accepts spacecraft balls
as ordered `{start_s, stop_s, centre_km, reach_km}` tuples, a phase, its
origin epoch in seconds, a prepared angular limb session and the smallest
sample step in seconds. Callers must enclose the entire trajectory on
each supplied span in the scene frame and time scale. The planner accepts
only cells from its bound screening adapter.

For a spacecraft ball `(c, d)`, the Earth vector lies in `(−c, d)`.
Given a lunar position ball `(m, e)`, the spacecraft-to-Moon vector lies
in `(m−c, e+d)`. Write *r* for the norm of the relative ball's centre,
*D* for its reach and *R* for the body's radius. When *r−D > R*, the
direction spread is at most `ρ = asin(D/r)`. The angular radius lies in
`[α_min, α_max] = [asin(R/(r+D)), asin(R/(r−D))]`.

The exact fixed-axis sweep against the centre direction has extrema
`θ_min` and `θ_max`. Clearance lies between `θ_min−ρ−α_max` and
`θ_max+ρ−α_min`, padded outwards by 1e−8 degrees. Both limits must
lie strictly inside the requested envelope for a proof. Only gap-free
support covers a whole phase. At the attained frozen minimum, clearance
is at most `θ_min+ρ−α_min`. At the attained maximum it is at least
`θ_max−ρ−α_max`. Either bound can establish a violation if it remains
outside the allowed envelope after padding. Up to three bisections can
resolve an inconclusive cell when its children are at least one finest
step long. Exact tangency retains the inclusive sampled comparison.

In mode sections, proved subspans can replace interior limb checks.
The runner retains state validation, both section endpoints, the other
rules and the first sampled failure. It reconstructs skipped rules at a
failing sample. Untagged plans keep their shared grid. If every sample
passes, a proven inter-sample violation still rejects the transition and
records its interval and bounds in `angular_phase_checks`.

Profile counters ending in `_certificates`, `_fully_certified`, `_refuted`
and `_certified_skips` count supported subspans, fully supported rule
phases, proven violating rule phases and omitted rule evaluations.
Other rules may still need every epoch. See the
[fleet measurements](refined_fleet_scaling.md#continuous-earth-and-moon-clearance-over-slews).

### Battery state at phase boundaries

The compact verifier integrates the declared bus and phase loads in time
order. It credits a stationary panel's minimum generation only in fully lit
intervals shortened at each end by half the longest integration step plus
a rounding allowance. This ensures that the midpoint used by every replay
grid lies in sunlight whenever generation is credited. The first pass gives
slews and service zero generation credit. The verifier still checks that service
pointing exists at the required resource midpoints.

Each update applies the charge or discharge efficiency and power limits,
then clips stored energy to capacity. A full battery cannot save a surplus
for a later eclipse. After an insertion the planner propagates the bounds
through the revised timeline, including every downstream phase.

If this first pass cannot prove reserve, the verifier samples phases up to
180 seconds long on every original resource grid. For each grid it stores
the cumulative change *d* and the ending charge *c* for a full battery,
allowing negative values to keep the estimate conservative. The ending
bound for input *x* is `min(x + d, c)`. The minimum over the phase has the
same form using the smallest prefix values of *d* and *c*. The verifier
takes the lower envelope across grids at each boundary. These
`sampled_phase_transfer` rows use the actual midpoint power, including
during motion. Longer phases retain their analytical bounds. If reserve
remains uncertain, or the model or mesh is unsupported, the verifier
replays the whole timeline from the declared initial state.

The detailed report stores the path proof and the latest accepted energy
history under `attitude_planning.standby_certificates`, keyed by spacecraft.
The bounded summary carries `standby_certificate` on its asset row. For
`phase_energy_lower_bound`, each phase gives its span, scope, mode, load,
generation floor and lower bounds on entering, minimum and ending energy.
Activity scopes identify requests. For articulated panels,
[`terminal_hold_lower_bound`](solar_generation.md#terminal-hold-reserve-certificate)
records the result separately for each cadence after exact prefix replay.
A sampled fallback records `sampled_full_timeline`. Final transition, horizon and resource checks run
without these certificates on booked spacecraft. A disagreement stops
publication. The bounded planner starts a [fresh independent audit](refined_fleet_scaling.md#parallel-audits-for-bounded-verified-routes)
after the winner's demand snapshot validates. Retries may reuse matching
trial proofs. Discarded proposals receive no winner audit. Wholly idle spacecraft retain the separate
idle reserve check.

## Payload loads

Declare the bus contribution in each mode. The detailed planner adds each
installed model's `idle_parameters/1` to every mode, then binds the selected
model's `activity_parameters/2` to the corresponding request. These increments
use watts and bits per second. The resulting mode appears in replay evidence.
For example, the [camera](imaging.md) adds 2.75 W throughout the timeline
and 4 W more only during collection. A brake or wait that inherits the
source bus mode keeps its idle loads and drops the activity increment,
including image generation. A passive reflector keeps the original mode
through braking. Static request costs remain separate. In a bus mode with
`payload_power_as_heat` set to true, the same extra watts enter the
thermal node as heat. The workbench uses this conservative hot-case assumption.

During [stored-data transmission](transceiver.md), a positive mode
`delivery_rate_bit_s` reserves the entire recorder read port. This rate
adds across loads and bypasses the allocated channel’s `downlink_rate_cap_bit_s`.
It must fit both the read bandwidth and the inventory including concurrent
admitted writes. The recorder reports actual delivery as `delivered_bit`.
The full displaced contact offer counts toward `unused_downlink_bit` and
is identified separately as `preempted_downlink_bit`. The pre-empted amount
is a subset of unused downlink. Adding them double-counts it. Normal allocated
playback resumes at the mode boundary.

## Explicit initial state, mounts and roll

The study names its mission file relative to the study file and declares:

- Observation and integration resolution plus the existing window-refinement
  settings. The same checked state sampler is used for geometry and pointing.
- Per-asset angular-rate norm, angular-acceleration norm, and settling dwell.
- A known initial quaternion, inertial angular velocity, epoch, frame and time
  scale, or `initial: null` for unknown.
- Per-model pointing configuration. The surface models require a fixed
  `body_to_payload_quaternion` and `roll_reference_inertial` vector.
- Profile cadence, derivative interval, candidate-start spacing, start-search
  budget, and additional model-evaluation budget.

Quaternions use Hamilton `[w,x,y,z]` active **body-to-inertial** rotations.
Angular velocity and acceleration are three-component inertial vectors, in
**degrees/second** and **degrees/second²**. The initial state must match the
asset's frame and time scale; no conversion is implicit. The Earth reference
adapter accepts explicit J2000/UTC metadata. The generic core accepts other
consistent inertial frames and time scales. An initial state can predate the
trajectory; its persistence is then an ideal control assumption, not a measured
state estimate or covariance propagation.

The illumination normal or camera boresight alone does not determine a full
spacecraft attitude. For both built-in surface models, payload +Z follows that
direction; payload +X follows the projection of the declared inertial roll
reference onto the perpendicular plane. The mounting transform then maps body
axes through payload axes to inertial axes. If the roll reference becomes too
nearly parallel to the pointing direction, orientation remains unknown rather
than choosing a hidden replacement rule.

A model declares a rigidly mounted law with `Model.pointing_law/2`. The
[attitude package](../../../orbital_attitude/README.md) resolves its primary
direction, roll and mount at each epoch. Discovery evaluates the required
geometry. Physical admission checks the achieved axis. During transitions,
the same body pose drives panels, thermal surfaces and keep-out checks.

A full report stores a `pointing_law` per activity and the acquisition and
terminal phases per asset. Reconstruct the timeline with
`Orbital.MissionAnalysis.Attitude.Plan.profile!(report, asset_id, frame, scale)`.
Bind geometry batches by request id to evaluate it or export an AEM. Each batch
returns the original state, scene and prepared site for the requested epochs.
The `attitude_profile` arrays retain the sampled check evidence. Site checks
store position and Earth rotation at each epoch. The mirror also stores the
Sun direction. The roll reference lives once in the segment law. Intervening
epochs use the law or analytic motion phase.
For Earth reference reports, `{profile, sources} = Orbital.MissionReference.Attitude.Reference.profile!(report, asset_id)`
reconstructs the trajectory and sessions. Pass both values to
`Orbital.Attitude.Profile.reference_many/3` or `Orbital.Attitude.Aem.export/3`.

The imager and reflector independently compute the site direction during
physical evaluation. Their 1e-7 degree achieved-axis consistency check detects
a pose inconsistent with the commanding law. It supplies no sensor accuracy
or allowed pointing error. The independent audit reconstructs the site line
of sight from geodetics, inertial position and the saved rotation matrix.
It checks the mirror bisector against the reported Sun direction. Independent
Sun ephemeris validation requires source replay.

Setting an example asset's `initial` value to JSON `null` preserves its geometric
opportunities but leaves acquisition unknown and schedules no activities on that
asset. Missing attitude configuration, missing profile callbacks, missing profile
configuration or derivative coverage also cannot produce a supported activity.
Provider errors abort analysis; they are not relabeled as physical infeasibility.

## Activity profile checks

Each tested activity includes its start and end. The planner differentiates
the two-vector frame when the geometry supplies rates. Position and velocity
give radial nadir. A site uses the scene spin and a mirror also uses the Sun
direction rate. On the cached scene the velocity model uses LOD-adjusted
Earth spin and right-sided Sun chord derivatives at interior knots.
The planner differences angular velocities at `t ± h` for angular acceleration.
Value-only sources use shortest-quaternion differences, requiring the wider
window from `t - 2h` to `t + 2h`. The law stays fixed across that stencil.
Unresolvable floating-point epoch differences remain unknown rather than implying
zero motion. Quaternion sign changes do not represent physical rotation.

Each sampled profile point must satisfy both the model's existing physical checks
and the asset's rate/acceleration norms. Actual epoch differences are used in the
numerical denominators. The derivative interval must resolve the declared rate
envelope (`2h × maximum rate < 180°`), but actual fast motion, aliasing and internal
violations can still remain undetected. This is sampled evidence, not an
instantaneous derivative bound or continuous tracking certificate.

`profile_step_s` controls internal activity sampling. `derivative_step_s` is a
separate control from both the profile cadence and the existing model's fixed
tracking lookback. The model's mirror-normal/boresight-rate check still applies;
the new body profile additionally includes the declared roll and mount geometry.
Activity records contain the frame, sampled quaternions, inertial rates and
accelerations. Rate/acceleration agreement should be checked at finer settings
before treating a close-to-limit result as useful operational evidence.

## Constructed transitions

The planner does not assume tracking activities end at rest. Given source and
destination quaternions and inertial angular velocities, it constructs:

1. Constant-axis braking from the source tracking velocity to rest.
2. A rest hold if time is available.
3. A shortest-axis triangular or trapezoidal rest-to-rest slew.
4. The declared rest settling dwell.
5. Constant-axis acceleration into the destination tracking velocity, ending at
   its required orientation and velocity.

For rate bound `v`, acceleration bound `a`, and rest-to-rest angle `theta`:

```
triangular slew:  T = 2 sqrt(theta / a)          when theta <= v²/a
trapezoidal slew: T = theta / v + v/a           otherwise
```

Angles are degrees and times seconds. Braking takes `|omega_source|/a` seconds;
ramping takes `|omega_destination|/a`. Their orientation changes are included in
the required rest-slew endpoints. In every constructed phase angular velocity
and acceleration are collinear, so integrating their rotation vector within that
phase gives the orientation. General noncommuting motion is not assumed to have
this property. Reported terminal orientation and rate residuals expose numerical
closure at the destination.

The motion phases are a constructive path with an analytic rate/acceleration
envelope under these assumptions, not a globally minimum-time solution. Angular
acceleration can change instantaneously: jerk, inertia, actuator torque and
saturation, momentum storage, disturbances, structural response and achieved
settling behavior are outside the model. The settling dwell occurs at rest
before ramping into tracking; it is not a dynamics prediction of settling while
following the target.

The [path constraint policy](path_constraints.md) adds Sun and inertial
pointing checks along intermediate transitions. The configured rules and their
reported coverage determine which constraints the planner screened. A motion
result alone supplies no optical safing or execution authority.

## Scheduling and explanations

The planner preserves value-first greedy request selection and declared static
resource budgets. It searches explicit candidate start times within each refined
opportunity. The existing `asset_separation_s` remains a minimum activity gap
alongside the required transition time; it is no longer the only transition test.
It does not add a separate idle period on top of the kinematic transition.

Every candidate checks acquisition or its predecessor transition, the sampled
tracking profile, and the transition to any already selected successor. Thus an
earlier insertion cannot invalidate a higher-priority activity already selected
later. The final transition graph is rebuilt chronologically, so its evidence
reflects accepted insertions rather than stale selection history.

Reasons distinguish insufficient incoming/outgoing time, sampled rate/acceleration
violations, physical rejection at an additional activity sample, resource or asset
conflicts, and unknown pointing/acquisition evidence. If no tested start works,
the result is `infeasible_on_tested_start_grid`, not proof that no continuous-time
schedule exists. Truncated searches remain unknown. No initial pose is synthesized
from the first desired pointing direction.

`max_candidate_starts` bounds each opportunity's search. `max_evaluations` bounds
uncached pointing calls and additional activity-physical-check calls across the
attitude scheduler; its counter is `attitude_planning.model_evaluation_count`.
Ordinary geometric grid/refinement calls and the core's final endpoint checks
retain their separate limits and counters. Profiles cache results by asset,
request and numeric epoch. Budget exhaustion aborts the analysis instead of
returning a partially checked schedule. Source samplers/model callbacks must stay
deterministic under the captured assumptions.

### Screening shared-demand routes

The compact fleet planner separates the relaxed shortlist from physical
proposals. It first checks non-replenishing activity budgets. For each
remaining fixed start, it samples both endpoints and plans acquisition from
the committed predecessor with the verifier's endpoint rates, agility limits,
mode switches and wait policy. An infeasible acquisition stops the attempt
before outgoing or terminal planning. Survivors reuse the poses and plan.
On mode-tagged plans it also probes the built-in body-limb rule on moving
sections, using the coarsest requested grid and both section boundaries.
The clock starts at the actual section origin, even on a departure from a
fixed park attitude. At phase boundaries the planner uses the verifier's
phase ownership and the section's mode.

A violated sample rules out that transition. Passing a probe proves nothing
about other samples, other rules or the continuous path. Untagged plans,
stationary holds, unsupported rules and sections whose estimated sample
count exceeds the smaller of 128 and the configured limit go through ordinary
verification. The screen does not change the wait policy. A different rule
may fail earlier in an unscreened replay.

After the path checks, the existing [phase energy bound](#battery-state-at-phase-boundaries)
can certify reserve. When the lower bound is inconclusive, the planner can
also prove a refusal for a deterministic battery model. It evaluates at most
2,048 original coarse intervals that begin between one hour before and
one hour after the start of the last activity. The initial charge applies
when the window reaches the horizon start. Otherwise the planner assumes
full capacity at the cut. The intervals can include the return maneuver
and terminal hold. Each mode and phase sets the load. At fixed
generation and load, adding the same stored-energy increment and clipping
at zero and capacity preserves charge order. A breach even from this upper
bound rules out the route. Otherwise sampled replay decides.

For successive appends the planner retains one sampled battery checkpoint
per cadence at the last activity end. Reuse requires an identical prefix,
including motion phases, modes, absolute times, initial state and mesh
boundaries. The previous terminal transition is always replaced. Final
checks discard proposal checkpoints and rebuild the timeline independently.

Each refused start carries a `route_screen` witness in its attempt. The
shared-demand summary distinguishes the shortlist, static refusals, screen
refusals, physical proposals and accepted bookings. Battery refusals still
count as physical proposals because the path has been checked. Callbacks count
against the same evaluation limits as verification. Set `route_screens: false`
in `shared_demand` for an unscreened control, or `battery_checkpoints: false`
to isolate checkpoint reuse.

The bounded planner keeps its relaxed timing search. Before spending a
trial it probes both changed edges when present, memoizing by directed pair of
opportunity IDs and start epochs. A path refusal excludes just that edge.
A battery refusal applies only to that draft and consumes a path replay
without spending a repair. After four screen refusals per
allowed repair, search resumes with ordinary trials. The winner still goes
through independent replay under the standby policy.

## Optional path constraints

The separate [path-checking policy](path_constraints.md) now evaluates declared
rules during activities and transition phases. It includes explicit shared modes
and reflected solar-cone exclusion bounds. The original attitude example has no
path policy and retains its kinematic-only behavior. Enabling path checks does
not add unspecified constraints or continuous certification.

### Geodetic exclusion regions

Use the same geodetic latitude and east longitude as a surface site. The
reflected-beam rule protects the closed disk of surface points within
`radius_km` geodesic distance of that zero-height centre. It evaluates a
conservative enclosure, so possible overlap can reject a safe pointing.
The [event detector](orbital_events.md#geographic-regions) instead takes an
angle on the scaled sphere. Both use the scene body's reference ellipsoid.

The old construction treated geodetic latitude as a radial direction and
placed the beam centre on a 6,378.1363 km sphere. The surface offset below
is the WGS 84 geodesic from the intended centre to that direction's
ellipsoid intercept. The 3D offset includes the radius error as well.

| Centre | Axis error (deg) | Surface offset (km) | Old sphere to site (km) |
| --- | ---: | ---: | ---: |
| Equator, catalogue reference | 0 | 0 | 0.0007 |
| 45° regression | 0.192423 | 21.385 | 23.904 |
| 80° synthetic exclusion | 0.066021 | 7.326 | 21.994 |
| Either pole | 0 | 0 | 21.384 |

The catalogue uses only the direction. Both fleet designs, the reference
studies and the workbench assessment example use the 25 km disk at 80° N,
0° E. The workbench starts with an empty exclusion list by default.

#### Bounds for samples and fixed holds

Let `a` and `b` be the equatorial and polar semiaxes, `k = a/b`, and
`T(x,y,z) = (x,y,kz)` in body-fixed coordinates. This linear map takes the
surface to a sphere of radius `a` and preserves lines and tangency, so the
horizon for spacecraft position `S` lies at angle `acos(a/|TS|)` from
`TS`. A surface path of length `s` maps to a path of length at most `ks`.
Its endpoints therefore differ by at most `min(π,s/b)` radians on that
sphere. In physical space the chord is at most `s`, giving the enclosing
ball used for the [beam test](path_constraints.md#reflected-beam-and-exclusion-regions).

For unit direction `v`, differentiating `Tv/|Tv|` applies `T`, projects
onto the tangent plane and divides by `|Tv| ≥ 1`. Thus angular motion
grows by at most `k` about any axis. For a hold, transform the position-ball
centre at the start of the environment bracket used for the proof. At
centre distance `r`, reach `d` and rotation allowance `ω Δt`, subtract
`k (asin(d/r) + ω Δt)` from the initial scaled separation. Since
`|TS| ≤ k(r+d)`, also subtract the widest horizon `acos(b/(r+d))`, the
scaled disk radius and numerical allowances. A positive remainder for
every disk certifies invisibility. The proof requires `r-d > a`.
Otherwise the evaluator falls back to sampling unless a separate proof
already clears the reflected cone.

For full occultation the entire solar disk including the guard must fit
inside the apparent disk of the inscribed sphere of radius `b`. Every ray
hitting that sphere hits the ellipsoid. Near the limb this can retain a
beam even in full shadow. Cone misses and full solar visibility
use the enclosing sphere of radius `a`. The separate body-limb pointing
rule and cylindrical point-Sun shadow retain their own spherical models.

The offline [GeographicLib generator](../../../orbital_astro/test/fixtures/surface_caps.py)
uses [Karney's geodesics](https://doi.org/10.1007/s00190-012-0578-z).
All 512 WGS 84 boundary points at eight centres, four radii and sixteen
azimuths fit both bounds. Maximum surface length minus chord was 0.0162 m
at 25 km, 129.75 m at 500 km and 8,289.5 m at 2,000 km. Large disks can
therefore give looser beam bounds. These checks cover geometry only.

## Example and verification

With the checked-in assumptions, the first request runs approximately **91–131
seconds** after the initial epoch and the second **163–183 seconds**. The first
acquisition needs about **89.46 seconds**; the subsequent transition needs about
**30.72 seconds**, against available gaps of 91 and 32 seconds. The earlier
geometry-only result would not account for these motions.

Tests cover Hamilton and antipodal conventions, mounting/roll geometry, analytic
triangular/trapezoidal times, nonzero endpoint rates, phase rate/acceleration
bounds and terminal closure, sampled analytic tracking derivatives, small-angle
and epoch precision, explicit acquisition/unknown behavior, tracking rejection,
predecessor/successor insertion, final graph recomputation, source errors and
bounded searches, resource separation, both built-in pointing callbacks, replay,
and the reference CLI. The existing numerical baseline and resolution tests still
apply to their original evidence boundaries. There is no new independent external
attitude-dynamics or flight validation.

Validation for this slice: all 5,146 fast-suite tests passed (1,134 integration/
exhaustive tests excluded); all 66 focused analysis and mission CLI checks passed.
The two-request example was exercised, and formatting/whitespace checks passed.
Independent review confirmed the quaternion/kinematic conventions and insertion
checks. Its shared-resolution input-validation finding was fixed and covered by
a tagged-error regression. Full integration/exhaustive suites were not rerun.

The [frozen numerical baseline](verification_baseline.md) adds separately scoped
independent attitude/beam comparisons and frozen internal planner scenarios.
Its finite cases do not promote these results to continuous or flight validation.

## Full-horizon extension

An optional [planning horizon](planning_horizon.md) reserves terminal maneuver
time, checks terminal acquisition and hold through the end, and assesses idle
assets. It requires an explicit fixed inertial terminal attitude and payload
mode; missing declarations remain unknown. Existing studies retain their prior
initial-through-last-activity scope.

The optional [rigid-body torque model](rigid_body_torque.md) supplements kinematic
limits with declared inertia and net body torque capacity.

## Wheel-derived transition timing

Set an attitude asset's `wheel_timing_resource_id` to its reaction-wheel
resource ID, for example `"wheels"`. The planner predicts inertial angular
momentum from the initial wheel state, tracking, slews, the body disturbance
and scheduled unloading. It bounds rotor momentum and motor torque separately
for braking, the eigenaxis slew and the ramp to tracking. The controller caps
and settling time still apply. Omit the field to disable wheel-derived timing.

When no disturbance or unloading can change momentum, the route screen
can size each pair directly. Otherwise it checks endpoint rates and the
minimum travel time at the declared rate. Full replay uses the ordered
prefix. Greedy insertion rechecks downstream slews and the terminal return.
The final `wheel_timing_changes` list gives signed duration changes relative
to zero total momentum and zero bias. The resource checks sampled wheel
demand independently. A configured rigid-body torque box adds its own
independent check. See [wheel assumptions](reaction_wheels.md).
