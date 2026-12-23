# Sizing a reflector constellation

For a 10 lx spot and 54 m mirrors, the smallest passing complete layouts
among those tested at each altitude had **3,723, 2,688 and 2,944** members
at 561, 888.3 and 1,257.1 km respectively. Each held both sampled hours
across the reference sites and seasons. We included the published designs
among four SSO and eight Walker layouts per altitude. These minima apply
only to that selection. None of the 36 layouts
held the full work-area window or delivered even one step at 100 W/m² with
54–200 m mirrors. At 50,000 members, 340 m mirrors reached the energy target
throughout both hours on the two higher shells.

These are independent-site, sampled geometry estimates. A design that passes
still needs scheduling and physical verification. One of the examples below
lost its entire lighting window to a slew constraint.

## Reproduce or change the sweep

From the repository root, build the optional Rust illumination kernel and
write the nine reports to a scratch directory.

```sh
packages/orbital_reflector/native/illumination/build
cd packages/orbital_mission_reference
mix run dev/illumination_sizing.exs tmp/sizing
```

The [driver](../../../orbital_mission_reference/dev/illumination_sizing.exs)
runs one study at a time. It prints the label, wall seconds, complete layouts,
member-sample visits and content digest. To inspect a single layout, run
the following in `iex -S mix` in the same package.

```elixir
alias Orbital.MissionReference.IlluminationSizing, as: Sizing
Orbital.Reflector.Models.Illumination.Native.load!(
  "../orbital_reflector/native/illumination/target/release/liborbital_illumination"
)
shell = Sizing.terminator("dawn", 888.3, 21, 128, 5)
named = %{"id" => "dawn", "design" => %{"shells" => [shell]}}
report = Sizing.run!([named],
  sites: [[0, 0], [50, 2.37]], trace: [[0, 0]],
  profiles: ["lighting-10"], mirrors_m: [54], prefixes: [1024, 2048]
)
report["seasons"]
```

Pass a list of named designs with distinct IDs. Each
[fleet design](fleet_day_designs.md#explicit-planes-and-missing-slots)
can mix shells, inclinations, local times, uneven phases and missing slots.
All planes of a design must use one altitude because that altitude sets
the enclosing shell, default spot radius and comparison group. Alternatives
may use different altitudes. The generator limits Walker shells to 6,000
members and explicit planes to 6,000 slots each. The terminator helper
takes altitude in km, plane count, slots per plane and node spacing in degrees.
It centres the planes at 06:00 ascending local solar time and uses a ground
track delay of 240 s per degree. The phase increment in degrees is
`-360 × delay / nodal_period + 180 / slots`. Use `stagger: false` to omit
the alternating half slot and `phase:` for the first plane's phase.

The defaults use sea-level [latitude, longitude] pairs in degrees, a 45°
elevation mask, a maximum incidence of 89.9°, 1,361 W/m² incident flux,
0.9 reflectivity, constant 0.64 transmission, centred beams, a 0.533° solar
diameter and a disk of radius 0.95 times the zenith image radius. Set
`radius_km` to compare a fixed site area across altitudes. Other controls
include `elevation_deg`, `incidence_deg`, `transmission`, `efficacy` in lm/W,
`step_s` (integer, 1–3,600), `workers` and `dates`. All nine
[service profiles](reference_missions.md#service-profiles) can be compared
separately. The timed cases use 98 lm/W. Mirror sizes are square side lengths.

## How to read the report

The deterministic JSON study report has schema `illumination_sizing.v2`.
Its `sha256` covers the canonical report before that field is added.
`inputs` records the design list and digest, selected catalog definitions
with digests, epochs in UTC seconds from J2000, source hashes, optical and
sampling parameters and kernel version. Worker count does not affect identity.
Each row in `expansions` identifies a design and date, the expansion
digest, generator and order versions, and calibrated orbit classes.
The kernel reads members in global rank order with an index into the
class arcs. The reported `state_error_m` takes the maximum over classes
at each check time.

* Each `points` row groups one design, date, profile, mirror and latitude.
  `curve` contains [prefix size, fraction of effective site-seconds covered].
  The default checkpoints round each 5% increment up to a member. The
  complete design at `full_layout_n` is always included. The generator's
  spread ordering makes smaller prefixes nested. Slot offsets, occupancy
  and phasing mean even power-of-two prefixes can be nonuniform.
* Each site records longitude, clipped intervals with reasons, component
  boundaries, minimum full-fleet W/m², uncovered seconds and its first
  passing prefix. A `rejected` site has no usable request, e.g. no crossing.
  An `unreachable` site has a window but even the full layout falls short.
  Both make the all-site `required_prefix` null. Counts distinguish them.
  Fractions exclude rejected time and are null without effective demand.
  `reachable_p50` and `reachable_p95` use nearest ranks among reachable sites.
* For sites in `trace`, each component's `series` contains
  [epoch, first passing prefix, minimum simultaneous count, eligible count,
  full sum in W/m²]. Zero in either threshold column means unattained.
  `k_median` and `k_max` summarize reachable instants only.
  `invalid_mirror_visits` counts otherwise eligible beams lost to the
  small-mirror validity gate. `state_error_m` gives the orbit spot checks below.
* `seasons` takes the maximum required prefix over every requested date for
  each latitude and design, retaining nulls. `smallest_passing_layout` compares
  complete tested layouts at that altitude. To serve several latitudes with
  one layout, require the **same** design to pass each latitude.

## Relaxation and limits

The shared coverage resolver clips requests against site darkness and an
enclosing shell at equatorial radius + design altitude + 30 km. This margin
allows for J2 radial variation. The shell is a declared assumption. For each
effective component the sweep samples from its start, appending the exact end.
It never bridges gaps. Each member must clear the mask and solar half angle,
see the Sun outside the point-Sun shadow cylinder, have a valid specular
normal and satisfy the incidence limit. Its side must be at most 5% of the
nominal solar image diameter. The kernel uses the planner's projected ellipse
overlap and uniform-disk irradiance. It computes power per unit area once and
reapplies the dimension gate for every size.

At one instant, aim every eligible reflector at one site. Their nonnegative
sum dominates any booked subset on **identical states and instants** with
these same gates. The brightest k beams maximize the sum for k members,
so the first passing k is minimal. Separately, accumulate in ranked prefix
order to find the first passing prefix N. Both endpoints must pass, so
a step needs the larger endpoint N. Either endpoint may choose its own
contributors. Weight the step by its actual duration, including fractional
tails. The largest step threshold gives the first prefix covering every step.
Allowing all sites to use the same members independently loosens the result.

In exact arithmetic this gives an upper bound on planner credit and a lower
bound on the first fully serving prefix on the matched grid. The planner also
requires tracking, assignment, acquisition, dwell, handovers and resources.
The sweep flags sums within 1e-12 relative to target in
`near_threshold_samples` and requires a larger margin to claim passage.
The matched tests exclude ambiguous comparisons. The coarse sweep cannot
certify continuous service, other layouts or joint allocation. A short gap
can fall between samples, and failing one endpoint can discard a whole step.

### States and seasonal data

The four seasonal dates are 20 March, 21 June, 23 September and 21 December
2026. The January check uses 1 January. The seasonal table stores geometric
geocentric Sun positions at three-hour UTC knots from midnight through the
next midnight. To reproduce it, evaluate Sun minus Earth at those epochs in
the [DE440s excerpt](../../../orbital_astro/test/fixtures/ephemeris/README.md)
with Skyfield 1.55, taking Cartesian km without light-time or aberration.
Linearly interpolate positions and normalize. The same function drives
crossings and beam geometry. The IAU 2006/2000A timeline uses nominal zero
Earth-orientation parameters and the full J2000 to terrestrial rotation.
The ICRF vectors approximate J2000 axes. No network data are required.

The verified planner retains its January DE441 and Bulletin B source.
At 97 quarter-hour samples on 1 January, maximum terrestrial Sun separation
was 0.000324°. At −38°, 0° and 50° on Greenwich, the six geometric crossings
differed by at most 0.110 s. These checks do not establish a grazing-event
error bound.

Each calibrated J2 orbit supplies a single ten-second RK4 arc covering a
day plus one period. Cubic Hermite interpolation at elapsed time plus phase
delay and rotation by node minus nodal rate times delay reuse axial symmetry
without assuming exact repetition. At phases 0°, 73.123° and 287.65° and node
42°, maximum position discrepancies against separately initialized ten-second
J2 coasts were 0.249, 0.243 and 0.241 mm after 2, 12 and 24 hours across the
36 layouts. This checks numerical reuse only. It says nothing about force
model accuracy or other integration meshes.

## Coverage versus fleet size

The main sweep samples −38°, −20°, 0°, 20°, 35° and 50° at longitudes 0°
and 2.37° on the March, June and December dates. The longitude offset avoids
regular 45° phase aliasing. There were no rejected sites. At each altitude
the four SSO alternatives vary plane count and occupancy around the reference
layout. Eight Walker alternatives use delta at 53° and 70° and star at 70°
and 97.6°, each with 16 × 128 (f = 1) or 32 × 160 (f = 7).

The following percentages pool effective site-seconds over all three dates.
Each column takes the indicated fraction of the listed SSO layout, rounded
up. The work-area request is 32.292 lx over the full servable window below
−6° solar elevation. Its ends can approach the shell's shadow limit.

| km | Planes × slots | Side m | 25% | 50% | 75% | Full |
|---:|---:|---:|---:|---:|---:|---:|
| 561 | 17 × 219 | 54 | 0 | 0.01 | 14.86 | 47.38 |
| 561 | 17 × 219 | 100 | 28.86 | 64.56 | 68.87 | 70.36 |
| 561 | 17 × 219 | 200 | 71.35 | 74.14 | 74.64 | 75.12 |
| 888.3 | 21 × 128 | 54 | 0 | 0 | 0 | 1.53 |
| 888.3 | 21 × 128 | 100 | 0.26 | 50.50 | 64.86 | 68.00 |
| 888.3 | 21 × 128 | 200 | 67.53 | 74.46 | 77.11 | 78.43 |
| 1,257.1 | 23 × 128 | 54 | 0 | 0 | 0 | 0 |
| 1,257.1 | 23 × 128 | 100 | 0 | 42.19 | 64.33 | 68.91 |
| 1,257.1 | 23 × 128 | 200 | 68.58 | 75.92 | 79.06 | 80.85 |

The same full SSO layouts give the following work-area percentages by
season. Each triple is ordered by mirror side (54, 100, 200 m).

| km | March | June | December |
|---:|---:|---:|---:|
| 561 | 55.82 / 81.58 / 88.15 | 44.78 / 67.21 / 70.46 | 43.03 / 64.28 / 69.01 |
| 888.3 | 2.22 / 74.10 / 84.84 | 0.03 / 67.28 / 77.73 | 2.45 / 66.17 / 76.64 |
| 1,257.1 | 0 / 72.02 / 84.59 | 0 / 69.12 / 81.38 | 0 / 65.66 / 76.66 |

The best complete work-area layout at 200 m
was the 5,120-member 53° Walker delta at 888.3 km, with 90.95%.
For the two geometric one-hour windows at 10 lx, the 888.3 km SSO layout
at 54 m needed four simultaneous beams at the median and five at peak
on the equator. Its first passing prefix there was 2,010 in each season.
At 50° N the peak was four and the prefixes were 1,334, 1,344 and 1,343.

For 10 lx and 54 m, each cell below gives the peak minimum simultaneous
count and the first passing prefix over all 12 sites. The maxima can occur
at different instants.

| km | March | June | December |
|---:|---:|---:|---:|
| 561 | 3 / 2,378 | 3 / 2,021 | 3 / 1,868 |
| 888.3 | 5 / 2,208 | 5 / 2,200 | 5 / 2,173 |
| 1,257.1 | 9 / 2,139 | 9 / 2,208 | 9 / 2,139 |

All 54, 100 and 200 m energy curves were zero throughout `acceptance.json`.
The separate `energy.json` sweep spreads 100 planes of 500 members over
the corresponding SSO node span. It requires a 100 W/m² disk mean at both
endpoints of every step in the first hour after dusk and last before dawn.

| km | Side m | 12,500 | 25,000 | 37,500 | 50,000 | First all-site prefix |
|---:|---:|---:|---:|---:|---:|---:|
| 561 | 220 | 0 | 0 | 0 | 17.43 | — |
| 561 | 280 | 0 | 0 | 16.76 | 64.49 | — |
| 561 | 340 | 0 | 0 | 0 | 0 | — |
| 888.3 | 220 | 0 | 0 | 0 | 0.29 | — |
| 888.3 | 280 | 0 | 0 | 16.69 | 92.98 | — |
| 888.3 | 340 | 0 | 16.67 | 100 | 100 | 36,150 |
| 1,257.1 | 220 | 0 | 0 | 0 | 0 | — |
| 1,257.1 | 280 | 0 | 0 | 1.01 | 42.50 | — |
| 1,257.1 | 340 | 0 | 0 | 54.99 | 100 | 43,710 |

At 561 km, 280 and 340 m lose 448,644 and 2,377,162 member-samples
respectively to the validity gate. Near zenith the allowed side is only
about 261 m. Zero credit there reflects a model limit.

## Published single-spot comparison

[Timpe (2026), Tables 2–3 and sections 2.3–2.6](https://arxiv.org/pdf/2612.16208v1)
and [supplementary Table S4](https://arxiv.org/src/2612.16208v1) specify
dawn-ascending layouts with 54 m square reflectors. We tested the two 5°
layouts and the 45°/38 spacing at 2,000 km, all half-slot staggered.
At each of the six latitudes on Greenwich we sampled eight initial phases
spaced by one eighth of a slot, both one-hour windows, all four seasonal
dates and a 45° mask. For each phase we re-expanded the layout at the
start of each day. This is a sampled reconstruction, without a year-long
station-keeping simulation.

The paper's transmission function is
`0.1283 + 0.7559 exp(−0.3878 / sin(elevation))`. We bracketed it with
constants 0.56510 and 0.64121. The table gives minimum disk means in lx
at the lower transmission, and the worst first passing prefix across
phases, sites and dates at each transmission (low / high).

| km | Published fleet | Dawn min | Dusk min | 10 lx prefix | 12.5 lx prefix |
|---:|---:|---:|---:|---:|---:|
| 888.3 | 21 × 128 = 2,688 | 13.71 | 13.80 | 2,254 / 2,014 | 2,686 / 2,577 |
| 1,257.1 | 23 × 128 = 2,944 | 13.17 | 13.24 | 2,499 / 2,187 | 2,875 / 2,808 |
| 2,000 | 125 × 32 = 4,000 | 12.06 | 12.09 | 3,494 / 3,393 | — / 3,938 |

All three published fleets held 10 lx for 100% of sampled dawn and dusk
time at either transmission. The lower transmission at 2,000 km missed
8,860 dawn and 8,770 dusk site-seconds at 12.5 lx. This sensitivity uses
the train's 0.80 edge-to-aim ratio as a proxy by scaling the effective
threshold, equivalent to 78.4 lm/W. It is no general disk correction.
The six Table 3 zenith averages are checked separately in tests.

The paper tests nine locations with limb darkening, 10% ripple, dwell and
swap constraints. Our uniform disk mean allows every eligible beam at once.
The transmission bracket covers transmission only. We also use ellipsoidal
sites and a bare shadow cylinder. Fixed dates miss some worst cases, including
the paper's 12 December width driver. The agreement establishes sampled
sufficiency at those fleet sizes, without proving their optimality.

At 30° Sun depression, overhead illumination requires
`h ≥ (R + 50 km) / cos(30°) − R`, about 1,044.44 km or 1,045 whole km.
Without atmospheric allowance it is 986.70 km. The resolver also allows
off-zenith reach and geodetic tilt, so this overhead calculation is separate.
For energy, scaling the paper's 54 m counts of 0.85–1.97 million by area
gives `54 sqrt(N / 50000)` or 223–339 m. At 340 m, scaling the paper’s
1.08 and 1.33 million counts by (54/340)² gives about 27,243 and 33,549
members at 888.3 and 1,257.1 km. The corresponding prefixes of 36,150
and 43,710 are 1.33 and 1.30 times larger. Our both-endpoint disk threshold
and 50° N sample differ from a window mean at the aim point with a 45° N
energy band edge. Constant transmission replaces the Hottel curve and the
explicit 100 × 500 layout replaces a continuous density calculation.
The comparison does not isolate the individual effects.

## Matched planner checks

Run `tools/test orbital_bench --only-changed --jobs 1 -- test/site_irradiance_test.exs --include integration`
from the root. These tests independently audit the published beam evidence
and recompute all eligible sums and the sums restricted to discovered
windows on the planner's own one-second J2 states. Every credited step
passed both ceilings, with zero ambiguous comparisons.

| Case | Available s | Geometry s | Discovered s | Verified s |
|---|---:|---:|---:|---:|
| Dawn, 10 lx, roll reference −Y | 40 | 40 | 40 | 40 |
| Dawn, 10 lx, roll reference +Z | 40 | 40 | 40 | 0 |
| Dawn, 100 W/m², −Y | 40 | 0 | 0 | 0 |
| Dawn, 64 slots, 10 lx, −Y | 260 | 260 | 260 | 260 |
| Six-member battery-limited relay | 56 | 56 | 56 | 56 |

The first three runs use one 561 km dawn plane, three equally spaced
200 m mirrors starting at phase 352°, a 1 km disk at 0°, 89° E, a 45°
mask, an 80° incidence limit and fleet-day park poses. The horizon is
400 s from midnight UTC on 1 January 2026. We took seconds 105–145 of
the resolved dawn component as an absolute request with a 20 s minimum
booking and permissive gap budgets. Coverage is measured by credit.
The −Y run booked all 40 s. The +Z run refused both the full and minimum
trials. The incoming slew violated the limb rule. Neither case needed
a handover or exhausted the battery. Energy failed before a physical trial.
The generated 64-slot plane keeps the same altitude, phase, site, optics
and park policy. Over a 550 s horizon, members 1, 64 and 32 covered
seconds 105–365 with 97, 92 and 75 s bookings. Both handovers at seconds
202 and 292 met their 2 s overlaps. All three trials passed, with no missed
overlaps or lost steps. In the separate relay fixture, long holds exhaust the battery, while
three pairs with 20 s holds and two 2 s overlaps succeed. Both handovers
passed. These small checks do not validate large-fleet physical feasibility.

## Cost and sampling sensitivity

On an M1 Pro with four workers the main run took 48.54 s for 36 complete
layouts × 20 prefixes × 3 sizes = **2,160 points**. Each point includes
three dates, three profiles and 12 sites at 10 s. This amortizes to
1.35 s per layout, 22.47 ms per point and 3.42 ns wall per member-sample
visit across 14,172,705,216 visits. These include rejected geometry and
reuse across sizes and prefixes. They are parallel throughput figures.
Timing includes preparation, state checks, reduction and report hashing,
excluding builds and file writes. The 50,000-member sweep took 12.20 s.
The four paper runs took 7.43–7.60 s each. Runs were sequential.
A first version rebuilding arcs and checks per layout and date took
63.99 s for the main sweep and 18.46–18.62 s per paper run. Reusing
calibrations' arcs and checks, chunking native work and sharing the
generator's rotation expression preserved the curves and seasonal thresholds.

At 888.3 km on 20 March, with sites (0°, 0°) and (50°, 2.37°), the 21 × 128
SSO and 16 × 128 Walker delta at 53° took 0.45 s at 10 s and 2.47 s at 1 s.
The largest full-fleet coverage changes were 7.05 percentage points for SSO
(work area, 54 m) and 1.97 for Walker (lighting, 54 m). Among reachable
cases, prefix shifts reached 53 and 13 members respectively. At the equator
lowering the mask from 45° to 30° on the 10 s grid reduced the 54 m SSO
lighting threshold from 2,010 to 1,254. Refine time resolution and vary
site phase before relying on a threshold near a design decision.
