# Fleet-day constellation designs

A fleet day uses a fixed epoch, 2,000 fixed illumination sites and a continuous 24-hour horizon. Its spacecraft are selected from either of two 6,000-member designs. A run at 16, 64, 500 or 2,000 spacecraft takes a prefix of the same ordered design. The sites, payload templates and spacecraft already in the prefix keep their identities as the fleet grows.

## Running a design

From `orbital_mission_reference`, build a mission and planning study with
`ConstellationScaling.fleet_day_inputs!("illumination", 64, 2000)` or replace the name with `"mixed"`.
The first argument also accepts a decoded design map. To author a mission manifest directly, set its `constellation` field to the contents of a design file. Supply one asset per requested member with its ID, dry mass, payloads and resource budgets. The adapter assigns orbits in asset order. Each resolved asset has an `initial_state` containing J2000 `position_km` and `velocity_km_s` at the mission's UTC epoch.

The run records the original design and its digest, generator version, subset order, resolved design and digest, class calibrations, epoch Sun vector, each member's shell/plane/slot and the digest of the ordered Cartesian states. A resolved manifest can be saved and read back. The flat altitude, local-time and argument-of-latitude fields on independently authored SSO assets retain their first-order circular initialization.

## Twilight demand

Sites are indexed from zero. The benchmark assigns even-indexed sites an evening window from 18:30 to 19:30 local mean solar time and odd-indexed sites a morning window from 04:30 to 05:30. UTC is local mean solar time minus east longitude divided by 15°/h. A window crossing UTC midnight produces two request segments with the same site ID, priority and shared 40-second demand. The fleet still propagates and replays the continuous 24-hour horizon. The 2,000 sites produce 2,084 request segments.

At window centre on 1 January 2026, 1,255 sites (62.75%) meet the −6° solar-elevation limit in the checked-in environment model. Local twilight depends on latitude and season. This count describes the midpoints only. The planner evaluates visibility, actual illumination and all remaining constraints throughout each request.

Both drivers accept `--availability twilight`, `--availability twilight-wide` (two hours centred on the same local times), and `--availability all-day` (the inherited request bounds extended across the day). The study records the selected rule, and sparse runs record each site’s assigned interval in the requests. Demand is identical across designs and subset sizes.

For the one-second J2 integration and 30-second anchor mesh, the verified
fleet benchmark can [prepare trajectories in Rust](refined_fleet_scaling.md#batched-trajectory-preparation).
Use `--preparation-only` to measure the full fleet independently of discovery.

The verified fleet benchmark uses [native illumination discovery](refined_fleet_scaling.md#native-illumination-discovery)
for eligible summary runs. It keeps the full day for horizon screening and
limits interior proofs to the request and its timing guard. Use
`--discovery-only` to stop after writing opportunity partitions and
`--search-backend reference` for the Elixir search control. Certified
interiors are enabled by default on this workload.

### Shared demand across spacecraft

With `shared_demand` and attitude verification, compact partitioned planning
routes one spacecraft at a time in asset-ID order. Each verified 20-second
booking reduces that site's remaining demand by up to 20 seconds. A static
budget refusal, a [screen refusal](attitude_planning.md#screening-shared-demand-routes)
or a failed physical check leaves the demand available to later spacecraft,
including for a request split at midnight. Earlier spacecraft keep their
bookings. The planner does not search for another start inside a global
window. The joint search for up to twelve eligible windows is unchanged.

For the global planner, [publish partitioned window summaries and replay evidence](refined_fleet_scaling.md#shared-demand-windows-and-replay).
Only proposed and booked opportunities include the full source window.
Other opportunities retain its digest for verification on demand.
The [stream dictionary](refined_fleet_scaling.md#dictionary-records) shares
request-mode defaults and sparse overrides across the study, assumptions
and path policy. Reading the report restores the explicit request maps
and checks their enclosing study and policy digests.

The [bounded planner](refined_fleet_scaling.md#parallel-audits-for-bounded-verified-routes)
can plan later spacecraft while earlier winners undergo independent replay.
It validates each proposal against the exact remaining site balances in
asset order and returns a report only after all required checks pass.

## Illumination fleet

Four shells at 560, 600, 640 and 680 km have 1,500 members each. Each has two sets of five planes, centred near 06:00 and 18:00 ascending-node local solar time. Within each set the offsets are −1, −0.5, 0, +0.5 and +1 hour, with 75, 150, 300, 150 and 75 members. The shell centres are staggered by 7.5 minutes between adjacent shells. The study staggers starting phases by 0.419° per plane within each family, another 1.11° in the evening family, and 0.71° per successive shell. These fixed offsets distinguish the starting phases of neighbouring planes, families and shells. They provide no conjunction-avoidance guarantee. The design file records them to 0.001°. [Illumination design](../../../orbital_mission_reference/priv/constellations/illumination.json)

A sunlit mirror can serve a dark site near twilight. At 600 km a spacecraft directly overhead can remain outside the cylindrical Earth shadow until the Sun is about 24° below the site's horizon. The useful band depends on latitude, elevation and incidence constraints. A plane close to the terminator offers both evening and morning crossings. Using both ascending-node families distributes seasonal eclipse exposure. Sun-synchronous nodal motion maintains the orientation relative to the Sun on average. The manifest converts local time to RAAN using the apparent Sun direction from the checked-in model at the epoch.

## Mixed-inclination fleet

All six shells use Walker delta phasing. The 53°, 70° and 97.6° shells use layouts from the FCC's 2021 authorization. The other three use the 2019 application, with four extra members per low-inclination plane to bring the total to 6,000. Each shell uses a study assumption of inter-plane phase factor one. The polar shell uses the filed inclination directly. [Mixed design](../../../orbital_mission_reference/priv/constellations/mixed.json) · [FCC 21-48](https://docs.fcc.gov/public/attachments/FCC-21-48A1_Rcd.pdf) · [2019 Technical Appendix, Table 1](https://fcc.report/IBFS/SAT-LOA-20190704-00057/1773885.pdf#page=4)

| Inclination | Mean altitude (km) | Planes × members | Total |
| ---: | ---: | ---: | ---: |
| 53° | 550 | 72 × 22 | 1,584 |
| 97.6° | 560 | 6 × 58 | 348 |
| 70° | 570 | 36 × 20 | 720 |
| 33° | 590 | 28 × 32 | 896 |
| 42° | 610 | 36 × 36 | 1,296 |
| 51.9° | 630 | 34 × 34 | 1,156 |

## Explicit planes and missing slots

Use a nonempty `shells` list with distinct string IDs. The following design
has five active members. Slot 1 in plane 0 is absent. Slot 2 keeps its
original phase of 95°. The second plane uses the shell altitude and
overrides its inclination with a Sun-synchronous target.

```json
{
  "shells": [{
    "id": "example", "type": "planes",
    "altitude_km": 600, "inclination_deg": 53,
    "planes": [
      {"raan_deg": 20, "phases_deg": [300, 10, 95]},
      {"ltan_h": 6, "inclination_deg": "sso", "count": 3, "phase_deg": 12}
    ],
    "missing": [[0, 1]]
  }]
}
```

* Supply `altitude_km` (150–2,000) and `inclination_deg` (strictly between
  0° and 180°, or `"sso"`) on each plane or as shell defaults. Both may
  vary by plane. Sun-synchronous designs use `type: "planes"` and
  `inclination_deg: "sso"` in place of the former SSO shell type.
* Choose exactly one node coordinate, `raan_deg` in [0, 360) or `ltan_h`
  in [0, 24). Local time sets RAAN at the epoch using the Sun direction.
  Only the SSO target tunes the nodal rate to maintain that local time.
* Give `count` and `phase_deg` for uniform slots, or a list `phases_deg`
  for individual slots. Use 1–6,000 slots per plane. Phases are in [0, 360)
  and must advance strictly within one revolution from the first phase.
  Choose each plane's initial offset to set inter-plane phasing.
* Walker shells use `type` of `walker_delta` or `walker_star`, `id`,
  `altitude_km`, numeric `inclination_deg`, `total` T (1–6,000), `planes`
  P dividing T, integer `phasing` F in [0, P), `raan_deg` and `phase_deg`.
  The last two angles give the first node and first slot.
* Every shell accepts optional `missing` pairs of zero-based plane and
  slot indices. Each must identify a distinct nominal slot. At least one
  active slot must remain in the design. Within an orbit class, active
  slots cannot agree in both RAAN and phase to within 1e-9° modulo 360°.
  This check does not assess conjunction risk.

Plane and slot labels follow declaration order. List planes in node order
for a spread prefix. The generator never reorders planes by epoch-dependent
RAAN. For a list of length n, spread is the permutation of indices sorted
by their bit reversals at a common width. Plane j rotates its spread slot
indices by floor(count × j / number of planes) modulo count. A plane's
kth member has rank (k + ½) / count, with ties broken by entry j of the
plane spread permutation. Interleave shells by the same midpoint rule on
their ordered members, breaking ties by shell ID. Delete missing slots
after ranking so all surviving members retain their relative order.

`Orbital.Astro.Constellation.expand!(design, sun_direction, solar_year_s)`
returns ranked active `slots` and `evidence`. Pass
`evidence["resolved_design"]` back as the design to replay the nominal
planes with resolved nodes, explicit phases, effective targets and gaps.
`expansion_sha256` covers this map together with `generator` and
`subset_order`. The member's zero-based `class` indexes `classes` in
first declaration order. Each distinct altitude and inclination target
shares one calibration and one reference arc across shells.

On the development host, median expansion over seven warm runs took
31 ms for the illumination fleet and 30 ms for the mixed fleet, including
22 and 19 ms respectively for calibration alone. A 72-plane example with
one member per plane at 53° and altitudes from 501 to 572 km took 226 ms
(about 3 ms per class). These times exclude Cartesian state generation.
The seed model accepts neither eccentricity nor argument of perigee.
Classical [frozen-orbit design](https://ntrs.nasa.gov/citations/19920060700)
involves J3, which this J2 propagator omits.

## Geometry and propagation

For Walker inclination and integers `t/p/f`, the plane spacing is 360°/p for delta or 180°/p for star, the slot spacing is 360°p/t, and the offset between adjacent planes is 360°f/t. The design phase denotes elapsed time since the ascending node in fractions of a draconitic period. Shell selection interleaves proportional midpoint ranks. Within each shell, midpoint ranks preserve the different plane occupancies. Spread plane ranks break ties, and a plane-dependent rotation of the slot order distributes nodal phases. [STK Walker conventions](https://help.agi.com/stk/Content/stk/tools-12.htm)

The first-order secular J2 node rate gives the initial estimate of SSO inclination (Vallado, *Fundamentals of Astrodynamics and Applications*, secular perturbations). With the constants and sidereal-day conversion in Vallado’s Example 11-2, the circular formula gives 98.62682° at 800 km. The shipped designs instead use the reference mission’s specified solar year of 31,556,925.216 seconds. The 705 km result rounds to 98.2° in NASA’s worked example. [Vallado Example 11-2](https://github.com/CelesTrak/fundamentals-of-astrodynamics/blob/main/software/matlab/ex11_2.m) · [NASA worked example](https://ntrs.nasa.gov/api/citations/20205004141/downloads/Introduction%20to%20Orbitalaft%20Engineers%20CHARTS%20REV%20A.pdf#page=108)

Each orbit class starts with one circular osculating seed at its ascending node. RK4 uses the production J2 acceleration and a 10 s maximum step. The generator locates the next ascending node by bisection and integrates radius and osculating inclination with time-weighted trapezoids. It adjusts seed radius and inclination until the mean radius matches the requested altitude plus Earth's equatorial radius. For Walker shells it targets mean inclination. For SSO it targets the **measured** nodal advance of 360° per specified solar year. At 600 km the first-order inclination is 97.7877°, the calibrated seed inclination is 97.7713°, and the mean inclination is 97.7765°.

A member at phase time τ takes the seed state at τ. Both vectors rotate about J2000 z by the design RAAN less the seed's secular nodal advance over τ. An autonomous, axisymmetric J2 field admits this rotation and time translation. The seed has zero two-body eccentricity at the initial node, while the perturbed orbit's osculating elements vary over time. A frozen-eccentricity seed would change the radial excursion.

The previous initialization put two members in one 600 km SSO plane at osculating arguments of latitude 0° and 45°. Their separation fell to 34.213° after 86,400 s. The following checks propagate new 45° pairs independently. The angular change compares osculating separation at the last whole nodal period before 24 hours with its initial value. The largest one-day difference between a member and the rotated, time-shifted seed was below 0.01 mm on a 60 s comparison grid. The angular residual includes periodic terms from eccentricity and apsidal motion. The 0.005° test bound applies to this pair and duration.

| Shell | One-day sampled altitude band (km) | Change in separation (°) |
| --- | ---: | ---: |
| Twilight 560 | 557.42–564.83 | +0.001001 |
| Twilight 600 | 597.44–604.81 | +0.000906 |
| Twilight 640 | 637.45–644.78 | +0.000882 |
| Twilight 680 | 677.47–684.76 | +0.000859 |
| 53° | 545.52–556.48 | −0.001302 |
| 97.6° | 557.43–564.83 | +0.001002 |
| 70° | 567.17–575.30 | +0.000485 |
| 33° | 582.85–598.07 | −0.004463 |
| 42° | 604.06–617.33 | −0.002894 |
| 51.9° | 625.43–636.50 | −0.001320 |

These are geocentric radii minus equatorial radius, sampled each minute. The 40 km mean spacing leaves disjoint sampled bands for the twilight fleet. Mixed shells have 10–20 km nominal spacing. Station keeping, drag and conjunction analysis require additional models. Both designs propagate about the numerical model's fixed J2000 z axis.

Reproduce the shell calibrations, expansion timings and residuals from the reference package with `MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_shell_symmetry.exs`. The [fleet scaling guide](refined_fleet_scaling.md) reports service and end-to-end measurements.

## Battery-aware waits and terminal attitude

The spacecraft begins and ends the day at the same fixed parking attitude. It tilts the body +X panel from the sunward orbit normal toward the epoch Sun while preserving room for the +X Earth-limb rule. The study samples each member’s J2 orbit every 120 s for the day with 30 s integration steps. It uses the bisector of the first and last sampled angular-momentum directions as its reference normal. From 90° it subtracts the largest sampled Earth angular radius, the rule’s minimum clearance, the maximum sampled normal deviation and a 1° design margin. The smaller of the resulting cone angle and the angle to the Sun gives the tilt. The +Z roll axis follows the projection of the original ascending-node direction perpendicular to the panel. The horizon records the construction inputs and reference incidence. Path replay checks the resulting pose and slews against the limb, Sun and reflected-beam rules. Using a solar-inertial attitude with a fixed array has flight precedent in the PACE mission requirements. [NASA PACE requirements, MRD-381](https://ntrs.nasa.gov/api/citations/20250011414/downloads/Vol18_PACETM.pdf#page=43)

The fleet-day study declares 5 s each for entry and exit in the 100 W maneuver mode and a minimum 60 s in the 20 W, optically blocked standby mode. These are synthetic operating assumptions. Each switch window costs 0.139 Wh at the bus before generation and battery losses. A 60 s dwell saves 1.33 Wh relative to holding at 100 W. The spacecraft starts in standby. If a gap fits both slews, settling, switches and the declared parking dwell, the spacecraft returns to park and departs for the next activity. Shorter gaps use the stopped source attitude. A return to park keeps the preceding activity mode through braking and switches at rest before the return slew. The departure switch and acquisition slew use the maneuver mode. The [standby verification model](attitude_planning.md#standby-between-bookings) describes which intervals can use the fixed-pose certificate. All slews incur the configured phase loads. Each transition records the selected placement, phase times and mode overrides so the resource and path evaluators replay the same commands.

### Choosing the minimum park dwell

The first two members of each design used the full 2,000-site twilight day
and 40 s demand per site. Only the park dwell varied. In-place standby
kept its 60 s threshold. Run the [global benchmark](refined_fleet_scaling.md)
with size 2 and `--park-dwell` set to the value in the table. Incoming and
terminal columns count rejected proposals by the first attempted start.
Each triplet gives limb only, Sun only and both. Every activity path
failure involved the limb alone.

| Design | Park dwell (s) | Bookings | Incoming | Activity | Terminal | Battery |
|---|---:|---:|---:|---:|---:|---:|
| Illumination | 60 | 96 | 192 / 0 / 0 | 7 | 10 / 1 / 0 | 1 |
| Illumination | 600 | 96 | 149 / 0 / 0 | 6 | 42 / 7 / 1 | 3 |
| Illumination | 6,000 | 96 | 291 / 3 / 0 | 7 | 58 / 10 / 3 | 4 |
| Mixed | 60 | 96 | 108 / 20 / 0 | 5 | 10 / 11 / 0 | 13 |
| Mixed | 600 | 96 | 108 / 20 / 0 | 5 | 10 / 11 / 0 | 13 |
| Mixed | 6,000 | 73 | 170 / 15 / 1 | 5 | 17 / 10 / 0 | 6 |

The 60 s setting was the shortest tested dwell that filled all 96 tokens
in both subsets. At 6,000 s the mixed pair lost 23 bookings (460 s).
Token saturation limits what this subset can establish about larger fleets.

### Input preparation cost

Three production runs with 2,000 sites gave median input-build times of 0.273 s (mixed) and 0.275 s (illumination) for 64 spacecraft. At 256 spacecraft the medians were 0.947 s and 0.952 s. Extending the measured 64-to-256 slope gives about 21 s for 6,000 spacecraft on this host. The measurements include mission and study construction, including the extra J2 arc used to design each idle pose. The [complete fleet days](refined_fleet_scaling.md#complete-fleet-days-at-6000-spacecraft) measured 20.51 s for mixed and 20.16 s for illumination.
