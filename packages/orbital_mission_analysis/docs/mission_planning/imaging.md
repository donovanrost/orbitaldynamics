# Planning a frame image

The [imager plugin](../../../orbital_imager/README.md) tracks one target
throughout a collection and readout interval. One booking records one
rectangular frame. The duration includes transfer to the recorder. It says
nothing about shutter exposure. A line scanner would need a different pointing
law and along-track sampling model.

## Reference camera

The [Simera Sense TriScape100 specifications](https://simera-sense.com/products/triscape100/)
give a 580 mm focal length, 5.5 µm pitch, 4096 × 3072 global-shutter detector,
10-bit Bayer samples, 2.75 W idle, 6.75 W imaging and 1.26 kg nominal mass.
The [component layer](../../../orbital_mission_reference/priv/imaging/catalog/records/camera.json)
transcribes these inputs. The [design](../../../orbital_mission_reference/priv/imaging/design.json)
pins the optical and mass bindings and supplies synthetic pointing limits
and a compression ratio of one. The example uses the camera payload from
this assembly on an existing synthetic bus. It keeps the bus mass assumption.

For square pixel pitch p, focal length f and axis length N pixels, the
pinhole field angle is 2 atan(Np/(2f)). The reference fields are 2.225° by
1.669° to rounding. At 500 km nadir the model gives 4.7414 m per pixel and
19.421 km across the frame, consistent with the rounded published 4.75 m
and 19.4 km. Each Bayer photosite records one sample. Red and blue each
repeat every two pixels along either axis. Green occupies the other two
sites in each 2 × 2 tile. Reported GSD is the
photosite spacing, before colour reconstruction.

## Geometry and limitations

For background see Larson and Wertz, *Space Mission Analysis and Design*,
third edition, §§5.2 and 9.5, and Wertz, Everett and Puschell,
*Space Mission Engineering, The New SMAD*, Microcosm Press, 2011, §§8.3–8.4. The following local projection uses the scene ellipsoid.

Let ρ be slant range and ε the spacecraft elevation above the target's
geodetic tangent plane. In the plane normal to the line of sight a pixel
at frame centre spans ρp/f. The cross-range axis lies in both planes.
Projecting the orthogonal ground axis onto the image plane shortens it by
sin ε. Inverting this projection gives the larger centre scale
ρp/(f sin ε). The optional maximum GSD applies to this larger value.
These are principal scales, independent of detector roll. They do not bound
edge pixels, optical resolution, pointing error, smear or atmospheric effects.

Nominal swath is ρ times the detector width divided by f. The centred disk
test compares the requested diameter with the smaller nominal dimension.
It ignores changes in range across the field. Each full field angle is limited
to 10°. The frame must lie inside the apparent limb of the sphere inscribed
in the ellipsoid. For polar radius b, spacecraft radius r and boresight
off-nadir angle η, the available angle is asin(b/r) − η. This must exceed
the field half-diagonal atan(p √(columns² + rows²)/(2f)). The angular
triangle inequality then puts every detector ray inside the limb at any
roll. Every such ray intersects the ellipsoid. This conservative check needs
only a radius and an inverse sine per evaluation. It does not model terrain. Minimum elevation
uses the stricter site and request masks. The Sun test uses the target normal.
Off-nadir is the angle between the boresight and the negative spacecraft
position vector. A request can tighten the spacecraft limit. Height is
ellipsoidal, including negative heights. Horizon dip, topography and
refraction are excluded. The tracking rate is a sampled secant.

The [independent Python calculation](../../../orbital_imager/test/fixtures/geometry.py)
uses the WGS 84 ellipsoid, a fixed Sun along the first coordinate axis,
three geodetic locations and seven elevations at 500 km geodetic altitude. It intersects the rays at
eight edge and corner points and at half-pixel offsets about the centre.
Tests compare those finite differences within 0.000001 m and look angles
within 0.000002°. Changing from geocentric to geodetic spacecraft nadir
changed the angle by up to 0.179° on this grid.

For the equatorial examples below, the detector width runs across the
incidence plane. The last two columns give the excess of the exact
edge-to-edge chord over nominal width and of the nearest of the eight
sampled boundary points over nominal disk radius, respectively. The
second comparison measures conservatism on these rays. It cannot certify
a disk at arbitrary roll or on terrain.

| Off-nadir | Elevation | Width excess | Sampled radius excess |
|---:|---:|---:|---:|
| 0° | 90° | 0.0015% | 0.0009% |
| 13.89° | 75° | 0.0016% | 3.11% |
| 27.62° | 60° | 0.0019% | 14.46% |
| 40.97° | 45° | 0.0029% | 33.34% |
| 53.43° | 30° | 0.0054% | 33.34% |
| 63.61° | 15° | 0.0161% | 33.36% |
| 65.98° | 10° | 0.0288% | 33.39% |

The [limb fixture](../../../orbital_imager/test/fixtures/limb.csv) rolls a
diagonal towards the meridional limb and intersects all four corner rays
at latitudes 0° and 65° N. At both sites one ray misses at 5° and 8°
elevation. The check rejects all four such cases and accepts both sites
at 10° and 15°. The sphere understates meridional clearance by 0.116° to
0.469° on this grid. It also rejects three frames whose four tested rays
hit, at 8.5° at both sites and 9° at the equator. The example's 45°
off-nadir limit excludes these grazing views independently.

## Scheduling and resources

Use `request.value` for route utility. The optional helper multiplies priority
by the caller's clear-sky probability. The probability threshold is a
separate hard constraint. Neither the scheduler nor the model estimates
cloud cover.

The recorder receives columns × rows × bits per sample divided by the
assumed compression ratio. A raw frame is 125,829,120 bits. A ten-second
booking adds 12,582,912 bit/s. A resumed segment retains the original rate.
The recorder checks input bandwidth and capacity and drains only during
scheduled playback or externally allocated downlinks, subject to bandwidth limits. This is a
fluid transfer approximation without packet overhead or file priorities.
Supply bus-only power and generation rates. Each installed camera adds
2.75 W continuously and another 4 W during its own booking. Declared
static budgets are independent. Choose a different resource key for a
quota that should coexist with dynamic replay.

The refined screen first intersects the geodetic horizon spans. Over each
remaining block it bounds daylight by the motion of the Sun direction
and elevation by the spacecraft position ball. For position centre c,
line vector l from ground to c and radius d, an upper bound on the
off-nadir dot product numerator is c·l + d(|c| + |l| + d). Lower bounds
on the two lengths are max(0, |c| − d) and max(0, |l| − d). Uncertain
blocks proceed to the ordinary scalar search. The imager never accepts a
booking from a coarse bound alone.

## Joint planning

The [RF contact planner](transceiver.md) accepts a `captures` block in
`contact_plan`. Use one image request per site. Declare an integer scheduling
priority for every image, a minimum site-change interval for the geometric
route proposal and a guard around higher-priority starts. For example,
an asset with a single terminal alternative could use these entries.

```json
{
  "captures": {
    "priorities": {"image-a": 4, "image-b": 1},
    "site_change_s": 2,
    "capture_guard_s": 45
  },
  "demands": {
    "playback": {
      "kind": "delivery", "assets": ["sat"], "members": ["tx"],
      "direction": "transmit", "from_storage": true, "priority": 3,
      "starts_at_s": 0, "ends_at_s": 86400, "deliver_within_s": 5400,
      "min_session_s": 1, "max_session_s": 300, "min_gap_s": 0
    }
  }
}
```

The delivery demand covers the entire horizon for one spacecraft. Put
alternative terminals and clocks in its members. Each member must match
the demand's priority, window, direction, storage flag and minimum duration.
A spacecraft can instead have fixed periodic time or volume demands.
Do not combine the two target types on one spacecraft or supply a separate
shared-demand policy. All joint transmit sessions draw from the same
recorder on their spacecraft. The camera is the sole producer. A compressed
frame must contain a whole number of bits. A preload
(`initial_bit`) is allowed, with unknown age and no deadline. The planner
rejects multiple recorders, background or phase flows, receives, external
contacts and allocated passes. Imaging without a contact plan still supports
external playback.

The route planner screens fixed camera starts against each spacecraft's
available static budgets. Up to twelve affordable windows are searched
jointly. Larger sets are routed in spacecraft ID order. Independent routes
can run on four workers. Each route keeps affordable visits in descending
order of value times duration. Ties favour targets with fewer affordable
spacecraft later in the order, then the lowest opportunity ID. Only retained
visits consume shared demand. The allocator commits these
starts and RF sessions chronologically. Captures track the target. Playback
holds nadir with ideal antenna steering inside a body-referenced cone.
A zero steering limit gives a rigid nadir antenna. Each activity owns the
attitude exclusively. Candidate trials include slews, path constraints,
battery and recorder checks. The lane reservation includes terminal setup
and teardown. Handover between stations still applies across a capture.

A higher-priority upcoming capture caps playback at its start minus the
guard. A higher-priority link can displace a capture if a session can start
from the capture start up to, but excluding, its end plus the guard. This
test uses the current lanes, timing and already recorded bits. It cannot
count the proposed frame. The guard is a heuristic. Physical feasibility
is tested on the actual transition. Equal-priority RF starts favour the
earliest queued deadline.

After a refusal, the target gets at most one more proposal. The allocator
chooses the earliest strictly later pass on any spacecraft, breaking ties by
spacecraft and opportunity ID. It checks gaps to committed and pending work
and reserves enough budget for every pending capture on that spacecraft.
The new pass enters the same queue and gets the same live playback guard
and physical checks. The gap test cannot predict every slew. This greedy
procedure guarantees neither optimality nor delivery by the deadline.

### Reading the ledger

A capture becomes available at the end of readout. The recorder charges
continuous writes during acquisition. No playback can overlap that write.
A dormant demand wakes on capture. At a fixed information rate, a session
can use at most the whole seconds covered by inventory, subject to the
window, remaining target and session bounds. Shorter tails remain on board.
The oldest lot drains first. Equal relative deadlines on one spacecraft
put dated products in earliest-deadline order. Priority affects scheduling
and reporting, never the order of playback.

Under `contact_allocation.inventory`, each asset has a chronological
`backlog_s_bit` event history, `products`, transmission `slices` linking
source activity and session IDs, `totals` and `by_priority`. The undated
initial lot has a null source. Completion is the instant the last bit leaves
the spacecraft, including fractional times inside a session. Product latency
runs from capture end to completion. An incomplete product has null latency
and a reason. The downlink model excludes propagation and ground processing
delay. The delivery demand's `unmet` equals `late_bit`, including the fraction
of a transmission after the deadline and any bits still queued when the
deadline passes. Bits pending at the horizon with a later deadline are
`censored_pending_bit`. The demand reports `met: null` when only censored data remains and no bits
are late, `false` for any late bits and `true` otherwise. `remaining_bit` includes both overdue and censored
inventory and any residual preload.

## Run the example

From `packages/orbital_mission_reference` run

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_imaging.exs
```

For native preparation and solar contacts append `--platform-nif PATH
--prepare-nif PATH` with the extensionless library paths from the
[fleet guide](refined_fleet_scaling.md). Use fresh VMs. In IEx inspect a
compact single-spacecraft run with

```elixir
alias Orbital.MissionReference.{Attitude.Reference, ContactReplay, ImagingStudy}
{mission, study} = ImagingStudy.inputs!(1, 12)
report = Reference.run!(mission, study, ImagingStudy.options(mission))
:ok = ContactReplay.verify!(mission, study, report)
report["contact_allocation"]["inventory"]["demo-1"]["products"]
```

Source replay regenerates positions, Earth orientation and the pointing
law at saved profile epochs. From `orbital_bench`, use
`Orbital.MissionVerification.PlanValidation.Contacts.verify(%{"mission" => mission, "study" => study}, report)`
for an independent audit of the saved motion, recorder, lanes, sampled link
and deadlines. Full snapshots with resource samples additionally support
battery and data-budget replay. The checks do not certify between samples.

### Example results

The 16-spacecraft day has 256 targets, four workers, a five-second
Sun-axis check and ten-second resource integration split at phase edges.
The synthetic variant widens the reference transmitter to 12 MHz.
At 8,388,608 symbols/s, one information bit per symbol and 0.25 roll-off,
occupied bandwidth is 10,485,760 Hz. One raw frame takes 15 s. Ground G/T
is +12 dB/K. Each station has one antenna, five seconds each of setup and
teardown and a spacecraft handover of two seconds. Stations are at ±50°
latitude at longitudes ±120° and ±32° latitude at longitude zero. The lower
latitudes serve low-inclination orbits missed by a polar-only network.
The pilot's three-hour target left most completed frames well inside
their deadlines. A 90-minute target exposes deadline crossings during
service and separates late delivery from pending data.

The earlier study used four fixed five-minute allocations per spacecraft.
It collected 232 frames and drained 29,192,355,840 bits. The other 24 targets
lacked daylight. The first joint schedule selected 183 images and completed
181 deliveries. It lost 26 targets to exhausted observation budgets.
Budget-aware routing recovered all 26. Before retries it captured 217
images. Eight initial proposals failed incoming transitions, three failed
outgoing transitions, two conflicted with other activities, one protected
playback and one exceeded the tracking acceleration limit. Fourteen received
a later proposal and all fourteen succeeded. Only one target remained
unscheduled after an outgoing transition failure.

The 231 captures cover all 183 targets from the first joint schedule.
Across 115 sessions, 28,445,769,728 of 29,066,526,720 bits reached the ground.
Of the 226 completed frames, median latency was 1,920.08 s, the 95th percentile
was 10,683.46 s and the maximum was 16,743.45 s. The 90-minute deadline
shortfall rose from 2,298,478,592 to 2,801,795,072 bits. Five unfinished
frames had 620,756,992 bits pending inside their deadlines. Minimum sampled
excess link margin was 7.95 dB.

Each spacecraft starts with 48 tokens. Only accepted images spend a token.
The planner trimmed 75 visits across successive routes before reserving
targets. A target can be trimmed on several spacecraft. The initial column
excludes retries, which can use tokens released by refusals.

| Spacecraft | Initial proposals | Retries | Images (tokens used) | RF sessions |
|---|---:|---:|---:|---:|
| demo-1 | 48 | 1 | 45 | 18 |
| demo-2 | 0 | 2 | 2 | 2 |
| demo-3 | 0 | 2 | 2 | 2 |
| demo-4 | 0 | 0 | 0 | 0 |
| demo-5 | 13 | 0 | 13 | 5 |
| demo-6 | 17 | 0 | 15 | 11 |
| demo-7 | 0 | 3 | 3 | 3 |
| demo-8 | 1 | 3 | 4 | 4 |
| demo-9 | 0 | 0 | 0 | 0 |
| demo-10 | 48 | 0 | 46 | 19 |
| demo-11 | 36 | 0 | 33 | 9 |
| demo-12 | 29 | 1 | 29 | 15 |
| demo-13 | 16 | 0 | 15 | 8 |
| demo-14 | 7 | 2 | 9 | 8 |
| demo-15 | 14 | 0 | 12 | 9 |
| demo-16 | 3 | 0 | 3 | 2 |

On the same day, two fresh runs of each planner in opposite orders
averaged 94.16 s before budget-aware assignment and 82.77 s after it.
Both used native preparation and solar contacts. The new plan required
more trials. Compact recorder replay now reuses checks when the state is
unchanged and the same mode, phase and step duration recur without an
allocated contact schedule. During stationary holds with native trajectory
coverage, pointing also stays fixed. Every interval still counts against
the evaluation budget.

| Joint stage | Earlier mean | Current mean |
|---|---:|---:|
| Opportunity generation | 44.150 s | 44.122 s |
| Scheduling including proposal, trials and replay | 49.499 s | 38.087 s |
| Capture proposal | 34.294 ms | 70.892 ms |
| Capture trials (230 → 245) | 31.376 s | 23.588 s |
| RF trials including shorter retries (98 → 153) | 12.977 s | 10.863 s |
| Sampled resource replay | 29.888 s | 7.510 s |
| Final resource replay | 2.838 s | 1.199 s |
| Compact inventory report | 0.355 ms | 0.436 ms |
| Endpoint verification | 67.087 ms | 81.418 ms |

The stage timers overlap. The compact report omits sampled resource histories.
The [one-frame fixture](../../../orbital_bench/test/orbital/bench/plan_validation/delivery_test.exs)
retains them and compares the independent data budget with the capture ledger.
Its 245,760 bit/s clock requires 512 seconds of service per frame.
