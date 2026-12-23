# Configurable reference missions

The reference missions are synthetic illumination and optical imaging
experiments. Both use the same planning interfaces.

## Run and iterate

From the repository root:

```sh
mix orbital.mission.run --manifest priv/studies/reference_illumination.json --output tmp/illumination.json
mix orbital.mission.run --manifest priv/studies/reference_imaging.json --output tmp/imaging.json
mix test test/orbital_dynamics/mission_analysis
```

Each example currently schedules one request. Change the JSON payload limits,
target, duration, or resource budget and rerun. The focused tests run in under a
second after compilation on the development machine. Reports contain sampled
geometry, every eligibility check, assumptions, windows, selected activities,
resource balances, and reasons for rejection. `jq '.activities, .requests'` gives
a compact view. Failed check counts live under `.analyses[].failed_check_counts`.

All `_s` epochs are absolute UTC seconds since J2000 in these JSON examples;
durations are seconds. Positions and target radii use kilometers. Optical area
uses square meters, irradiance W/m², and GSD meters. Resource keys include their
units; `energy_wh` is an example declared cost, not power-system simulation.

The manifest reader rejects duplicate keys, unknown fields and unknown model
names. The reference adapter accepts at most 20 assets, 100 requests, a day of
propagation, and the core permits at most 100,000 sample evaluations. Environment
coverage must include the whole propagation interval. Missing capabilities,
physical ineligibility, scheduling conflicts, and model/environment errors remain
distinct. An environment failure aborts analysis instead of becoming a physical
rejection.

## What is shared

`MissionAnalysis.run/4` accepts existing trajectories and opaque requests. It
knows about asset identities, times, opportunity grouping, values, static budgets,
and scheduling. It has no illumination, imaging, Earth, or target-specific branch.
A model implements `capabilities/0`, `prepare/3`, and `evaluate/3`; evaluations
supply named boolean checks and JSON-safe metrics. The request's subject and the
run's context belong to the model. Trusted Elixir modules implement models;
manifest strings cannot load arbitrary code.

`SphericalScene` supplies shared surface geometry from an explicitly selected
body, inertial frame, time scale, and environment provider. `Illumination` and
`Imaging` use it; a communications or non-surface model need not. Analytic tests
also exercise a different central body and an opaque model without surface targets.
`Environments.Fixed` offers explicitly configured finite-coverage constant-Sun
geometry for controlled experiments. New environments implement `at/2` and
`describe/1`; the runner performs no implicit frame or time conversion.

`ReferenceMission` is a deliberately narrower convenience adapter: Earth,
circular initial SSO estimates, J2 propagation, two named surface models and the
checked-in JPL/IERS campaign environment for January 1–4, 2026. Arbitrary missions
use the core API with their own trajectories, models, and contexts. This establishes
an extension point; it does not implement every mission type.

This lives alongside the existing observation/downlink `CampaignPlanner`.
Its standalone `format: mission_analysis.v1` report is an experimental analysis
format, not a registered artifact schema, importable `MissionPlan`, approved plan,
or executable command sequence. No existing catalog or campaign contract changes.

## Physics and assumptions

### Orbit and environment

For a circular orbit, the first-order J2 secular node rate is

```
n = sqrt(mu / a³)
node_rate = -(3/2) J2 n (R/a)² cos(inclination)
node_rate_required = 2π / solar_year_s
```

At 600 km with the example year, this gives about 97.788° inclination. The
example 18-hour ascending node is a configurable assumption, not a requirement
for all illumination missions. Sun synchronism maintains approximate local
solar time; it does not guarantee visibility, continuous service, or sunlight.
RAAN is estimated from initial Sun right ascension plus 15° × (node hour − 12).
Initializing osculating elements from this mean-rate estimate and propagating
J2 does not produce an exact long-term sun-synchronous orbit. There is no drag,
orbit determination, maintenance maneuver or repeat-ground-track design here.

See the [first-order derivation in SatelliteAnalysis](https://juliaspace.github.io/SatelliteAnalysis.jl/stable/man/orbits/sun_synchronous_orbits/).
The environment adapter preserves the existing dataset's source revisions,
verified content identity, coverage and known limits in each report. It inherits
the explicit approximation of applying Earth rotation angle directly to J2000
axes; it does not apply precession/nutation or polar motion. Targets use spherical,
geocentric coordinates. Eclipse uses a cylindrical point-Sun shadow with no penumbra.

### Illumination

For unit spacecraft-to-Sun direction `s` and spacecraft-to-target direction `t`,
the required ideal flat-mirror normal is `normalize(s + t)`. The model predicts:

```
transmitted_power = solar_irradiance × mirror_area × cos(incidence)
                    × reflectivity × atmospheric_transmission
solar_image_diameter = 2 × slant_range × tan(solar_angular_diameter / 2)
nominal_ground_irradiance = transmitted_power × sin(target_elevation)
                           / (π × (solar_image_diameter / 2)²)
```

Ranges are converted to meters in these equations. This is an ideal uniform
solar disk, small flat mirror, and local planar ground projection. The example
uses 1361 W/m² and 0.53° solar diameter; see [NASA's solar irradiance reference](https://earth.gsfc.nasa.gov/climate/projects/solar-irradiance/science)
and [NASA's thermal environment course](https://ntrs.nasa.gov/api/citations/20220013453/downloads/TFAWS-2022-Short%20Course-Environments_Vector_Shading_MERGED.pptx.pdf).
All mirror size, reflectivity, transmission, rate and pointing limits are invented
reference assumptions supplied explicitly in JSON. Transmission is constant;
clouds, altitude-dependent attenuation, focusing, finite aperture edge effects,
limb darkening, random pointing error and achieved attitude are unmodeled.

Discovery checks visibility, darkness, sunlight, specular geometry, incidence
and tracking rate. The mirror dimension must be at most 5% of the image
diameter and elevation must exceed the solar half-angle. A partial footprint
can contribute. Put this declaration in each illumination request's `parameters`
alongside the elevation and darkness limits.

```json
{
  "site_service": {
    "region": {"kind": "disk", "radius_km": 1},
    "target": {"statistic": "region_mean", "unit": "W/m2", "value": 0.002}
  }
}
```

The target is an area average over the tangent-plane disk. It gives no
guarantee about the darkest point. Project the disk perpendicular to the
beam. Its axes have radii R across the ground azimuth and R sin(elevation)
along it. The area fraction of this ellipse inside the solar image equals
the covered fraction of the ground disk. Multiply nominal ground irradiance
by that fraction, then add all beams serving this site at the same epoch.

The payload may set `beam_pointing_bias_deg` (default zero) and
`beam_pointing_bias_axis` (`along_ground_azimuth`, the default, or
`across_ground_azimuth`). This fixed bias applies to the reflected axis.
A mirror-normal error δ can turn the reflected ray by up to 2δ. The model
translates the circle by range × tan(bias) along the stated axis for
photometry alone. Incidence, attitude, tracking and path checks retain ideal
aim. At zenith the axes are interchangeable. There is no statistical or
worst-case pointing claim.

For partial overlap orient x along the displacement d. The ellipse with
radii a and b has squared half-chord b²(1−x²/a²), and the solar image has
r²−(x−d)². Split the common x interval where those expressions agree and
integrate the smaller chord on each piece using circular segment areas
([Hughes and Chraibi](https://arxiv.org/abs/1106.3787)). The uniform-disk
assumption matters. With an assumed linear limb-darkening coefficient u,
central intensity divided by the disk mean is 1/(1−u/3), or 1.25 at u=0.6.
This illustration supplies no broadband correction. The model omits
curvature across long spots and variation in transmission with airmass.

For simultaneous service use [global shared scheduling](refined_fleet_scaling.md#summed-site-service).
The ordinary scheduler checks each singleton at its proposed start.
Both paths replay the booked samples each second, including both endpoints
and a shorter final step. Unrefined trajectories use cubic Hermite position
interpolation between supplied states. These are sampled checks. The
point-Sun shadow switch can be discontinuous and has a separate discovery
check.

Each report's `site_service` map is keyed by site ID. Each booked span
has `times_s`, `sums` and `contributors`. Each contributor records its activity,
asset and payload, including any specified bias. Values and input
triples (range in km, sine of elevation, transmitted power in W) align by
index. Half-open spans avoid double counting shared boundaries. The temporal
minimum and trapezoidal mean cover the union of request windows, including
zeros outside bookings. `time_at_target_s` counts covered time once and
`credited_s` applies the shared quota. `max_contributors` counts simultaneous
booked beams. No idle samples are stored.

### Continuous illumination

Use a separate request for each site and give it the existing disk and
region-mean target. Start with inline targets. Resolve the service interval
before discovery. For example, this applies an hour of strict civil-dusk
service to every site in a reference fleet day.

```elixir
alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission.Coverage}

{mission, study} = ConstellationScaling.fleet_day_inputs!("illumination", 6, 10, 1, "all-day")

resolved = Coverage.resolve!(mission, 7100, fn _request ->
  %{"rule" => %{"kind" => "solar", "event" => "dusk", "sun_elevation_deg" => -6,
               "offset_s" => 0, "duration_s" => 3600},
    "max_gap_s" => 0, "max_shortfall_s" => 0, "handover_overlap_s" => 2}
end)

study = Coverage.study(study, resolved)
shared = Coverage.shared(resolved, 4)
```

The second argument declares an enclosing geocentric shell radius in km.
The callback can choose different rules and gap budgets per site. Use
`"event" => "dawn"` with an offset of −3600 for the hour before dawn.
For absolute time use `%{"kind" => "absolute", "starts_at_s" => a, "ends_at_s" => b}`
with UTC seconds from J2000. The rule's duration is independent of the
request's `duration_s`, which gives the minimum length of each booking.
Adjust the study's activity-mode maps to the surviving request IDs before
running. The [fleet drivers](refined_fleet_scaling.md#continuous-service)
do this automatically, including admission and native backend setup.

The resolver uses the first descending (dusk) or rising (dawn) crossing
in the horizon. Solar elevation is geometric, measured from the ellipsoidal
horizon to the Sun's centre, without refraction. The default threshold is
the request's maximum target Sun elevation, recorded in the rule. A threshold
of −6° gives [civil twilight](https://aa.usno.navy.mil/faq/RST_defs).
A 0° gate, as in [the reflector sizing study](https://arxiv.org/abs/2612.16208),
is a different choice. The independent site-darkness limit still applies.

The resolver brackets crossings on a 120 s grid in the same pinned Sun and
Earth-orientation data as discovery, then bisects to a bracket at most
0.5 ms wide. It takes the dark side of an anchor and the admissible side
of each band edge. Grazing events that cross twice within one scan step
can be missed. Against Skyfield 1.55 `dark_twilight_day` with the checked-in
DE440s excerpt, the maximum difference over twelve non-grazing crossings
was 3.207 s (10 s test tolerance). Part of this difference comes from
the Sun model. Skyfield uses the apparent Sun, including light time and
aberration, while the planner uses a geometric direction. Repeating the
crossings with simultaneous geometric DE440s positions moved the events
1.25–1.77 s later than Skyfield's apparent crossings at these slopes.
The six sites span 45° S to 60° N.
The campaign table covers January 1–3, 2026 only. These checks give no
seasonal or near-polar error bound. Timing becomes more sensitive as the
elevation slope approaches zero.

For a shell radius r, the cylindrical shadow radius R, site geocentric
radius g, radial-to-geodetic tilt α and effective minimum elevation e,
use the following angles in degrees.

```text
e' = e − α
λ  = 90° − e' − asin((g/r) cos e')
D  = acos(R/r) + λ + α
```

The ground-to-spacecraft triangle bounds the central angle by λ. The
sunward edge can remain lit up to a further acos(R/r) below its local
horizontal. The two tilt allowances account for the elevation cone and
the Sun's depression relative to geodetic up. This is an outer bound
conditional on the declared shell. Leave headroom above the highest orbit.
The adapter checks trajectory samples, which cannot certify the radius
between samples. The bound omits atmospheric shadow widening, penumbra,
incidence, tracking and brightness. Fleet sparsity and operational refusals
inside the band therefore remain visible as gaps.

The resolved request records its rule, requested bounds, effective
components, Sun brackets and truncations in `parameters.site_service.coverage`.
Clipping uses `outside_horizon`, `site_not_dark` or `reflector_shadow`.
A dawn interval can start before the horizon. Neither end wraps to the
other side of the day. A missing event or no component long enough for a
booking produces `no_solar_crossing` or `insufficient_interval` in
`demand_distribution.rejected`. No empty request enters discovery.

Use `Coverage.shared(resolved, workers)` as the global `shared_demand`
option. Quotas and coverage use separate runs. Bounded planning, revision
and independent-request scheduling cannot consume coverage requests.
The workbench edits the disk and target only.

For coverage, both ends of a one-second step must reach the target with
the same booked contributors. The last step can be shorter. Each booking
counts only while tracking, after its incoming brake, slew, settling and
ramp. The check is sampled and does not bound light between samples.
Gaps are maximal uncovered runs inside each effective component. A leading
or trailing gap takes precedence over an interior classification. An
interior gap starting at a departure is a `handover` gap. A simultaneous
departure counts as one handover when it joins covered steps.
All beams ending there drop out together. The remaining beams must supply
the target throughout the preceding `handover_overlap_s` whole seconds
(default zero). A missed overlap fails acceptance without inventing a
dark interval.

`max_gap_s` limits each gap (JSON null removes this limit) and
`max_shortfall_s` limits the total. Neither stops the search. The report
counts covered seconds once, including partial service on unmet sites.
It gives coverage fractions against effective and requested durations,
every gap and handover, the smallest covered sum minus the target
(`min_margin`) and the smallest covered sum divided by the target
(`min_ratio`). Both margins are null when no step qualifies.
The mean includes subtarget tails. `surplus_beam_s` counts each member
whose removal alone would leave a step covered, weighted by step length.
Simultaneously removing all such members need not preserve coverage.

[Illumination sizing](illumination_sizing.md) compares sampled fleet sizes and mirror areas across seasons before scheduling.

### Service profiles

Use a profile to ask how much of a specified interval the fleet can
illuminate at a useful brightness. The [catalog](../../../orbital_mission_reference/priv/service_profiles.json)
defines the experiment. Each target is the **additional mean irradiance over
the site's disk** from all booked reflectors. The disk radius stays with the
site. Existing sky light, minimum brightness at any point, uniformity, glare,
clouds and electrical yield are outside the model. These examples cannot
establish safe lighting or regulatory compliance.

| Profile | Requested interval at each site | Target | Basis |
|---|---|---:|---|
| `pv-100-1h` | First hour after geometric dusk and last hour before geometric dawn | 100 W/m² | Low irradiance test point and energy scenario |
| `pv-200-2h` | Two hours on each side, with the same gates | 200 W/m² | Higher test point and longer scenario |
| `area-work-3fc` | Full servable window | 32.29 lx | Access ways, excavation and field maintenance |
| `area-work-5fc` | Full servable window | 53.82 lx | General construction area lighting |
| `search-10` | Full servable window | 10 lx | Exploratory search lighting |
| `emergency-egress` | 90 min from civil dusk | 10.76 lx | Initial average held for the full period |
| `event-ambient` | 3 h from civil dusk | 2 lx | Pedestrian lighting analogy |
| `event-sport` | 2 h from civil dusk | 200 lx | Semi-professional competition example |
| `lighting-10` | One hour after geometric dusk and one hour before geometric dawn | 10 lx | Single-spot lighting comparison |

The two PV levels are module characterization points in
[IEC 61853-1 Table 2, reproduced on slide 2](https://pvpmc.sandia.gov/app/uploads/sites/243/2022/10/driesse-2019-matrix-measurements-pvpmc.pdf).
They imply neither inverter start nor a particular energy output. There is
no universal 20 W/m² start threshold assumed here. Both brightness and
duration change between the two examples, so their difference cannot
isolate the effect of either variable.
[Timpe (2026)](https://arxiv.org/html/2612.16208v1) studies one and two
hours, 100–1,000 W/m² for energy and 10 lx for lighting. The PV variants
and `lighting-10` use the paper's geometric 0° gate for both anchoring and
discovery. A sizing comparison must also match which sides of the night,
latitude range, seasons, elevation mask and spot geometry are served.
The search scenario borrows only the 10 lx level. Its adequacy for finding
an object depends on contrast, terrain and the task.

For the work examples, [29 CFR 1926.56(a), Table D-3](https://www.osha.gov/laws-regs/regulations/standardnumber/1926/1926.56)
gives 3 and 5 foot-candles as minima for different operations. The catalog
uses those levels as disk averages. One foot-candle equals 1/0.3048² lux.
The [July 1, 2025 notice, 90 FR 28366](https://www.govinfo.gov/content/pkg/FR-2025-07-01/html/2025-11645.htm)
proposed rescinding these requirements. The table is a historical design
reference here.

The 2021 International Building Code as adopted in the
[2021 Seattle Building Code, §§1008.3.4–5](https://www.seattle.gov/documents/Departments/SDCI/Codes/SeattleBuildingCode/2021SBCChapter10.pdf#page=13)
specifies at least 90 minutes of emergency power and an initial floor
average of 1 foot-candle along an egress route. This scenario starts at
civil dusk and holds that average. It omits the initial 0.1 foot-candle
point minimum, 40:1 uniformity limit and permitted decline to 0.6 average
and 0.06 minimum. It cannot assess emergency power reliability.

The ambient event uses the P6 maintained horizontal average in
[EN 13201-2:2015 Table 3 as reproduced in Table A1.5](https://nsip-documents.planninginspectorate.gov.uk/published-documents/TR020005-000907-5.3%20ES%20Appendix%205.2.2%20Operational%20Lighting%20Framework.pdf#page=47).
This is a pedestrian class. The sports case takes 200 lx from the
[Victorian lighting guide, diagram 5](https://sport.vic.gov.au/__data/assets/pdf_file/0009/2259990/football-netball-soccer-lighting-guide-2012.pdf).
The two event durations and their civil dusk starts are scenario choices.

#### Converting illuminance

Divide lux by the study's luminous efficacy in lm/W. At the default
98 lm/W, 10 lx requires 0.10204 W/m². Radiometric targets pass through
unchanged. The default matches the reflected sunlight convention in
[Timpe's nomenclature](https://arxiv.org/html/2612.16208v1). The
[70–105 lm/W direct sunlight range](https://doi.org/10.1177/14771535850170040401)
is a sensitivity band, not a confidence interval for the reflected beam.
[Direct-beam measurements](https://doi.org/10.1177/096032718802000405)
found about 70 lm/W at 10° and 95 lm/W at 60°. The relevant path here is
from the reflector down to the site. Low passes may need more irradiance
than the default predicts. At 70 lm/W the required irradiance increases
by a factor of 1.4. The broadband optical model has no wavelength-dependent
mirror or atmospheric transfer.

#### Applying a mix

```elixir
alias Orbital.MissionReference.{ConstellationScaling, ReferenceMission.Coverage,
  ReferenceMission.ServiceProfile}

{mission, study} = ConstellationScaling.fleet_day_inputs!("illumination", 16, 2000, 1, "all-day")
mix = [{"area-work-3fc", 2}, {"pv-100-1h", 1}]
resolved = ServiceProfile.resolve!(mission, 7100, mix)
study = Coverage.study(study, resolved)
shared = Coverage.shared(resolved, 4, true)
```

Use one request per site. A single pair such as `[{"lighting-10", 1}]`
applies to any inline site name. A mix of different profiles requires
`site-N` identifiers. The mix uses the remainder
of N divided by the sum of positive integer weights, taking successive
blocks in list order. The example gives sites 0 and 1 work lighting,
site 2 PV, then repeats. Reordering requests or rejecting a site leaves
the other assignments intact. The deterministic site grid can alias
with the period. A period of two fixes longitude parity within each
slot and three fixes both latitude and longitude residues modulo three.
Check geographic balance before generalizing a comparison.

The paired rule has `kind: "union"` and an ordered `windows` list of
solar rules. The resolver retains the requested pair and anchor for each
child, merges touching or overlapping pairs in time order, then clips
each component. A missing required crossing rejects the site. The
denominator of `requested_fraction` is the duration of the union, excluding
time between components. The full servable window instead starts with
the entire study horizon as one absolute interval and keeps all eligible
parts, even on a polar night without crossings. Its darkness gate is −6°,
as for civil dusk. Use **coverage_fraction** for the fraction of eligible
time lit. The full-day requested fraction also counts daylight in its
denominator.

Every profile assumes zero gap, zero total shortfall and two seconds
of overlap at handovers. These are experimental service budgets.
`best_effort: true` removes the gap limit and allows the entire effective
duration to be missed, retaining the overlap rule. A dark site can then
meet its budgets. Use credited seconds and coverage fractions to judge
delivery. See the [fleet measurements](refined_fleet_scaling.md#service-profile-fleet-days)
for driver settings including zero opportunity margins.

The mission's `demand_distribution.service_profiles` records the selected
definitions, references, ordered mix, efficacy, overrides and SHA-256
of this selection excluding the digest itself. The full mission digest
also binds geometry, resolved requests and rejections. Each site carries
its `profile_id` in coverage. Preparation checks targets, gates, rules
and budgets against the recorded definitions and verifies the selection
digest. Later catalog edits do not change the replay of a saved study.
Reuse the resolved requests and demand distribution across fleet sizes
only when sites, request constraints, horizon, definitions and enclosing
shell stay fixed. Use the new fleet's assets and study mode maps.
Preparation still rechecks the resolution and shell.

### Imaging

The [frame imager](imaging.md) tracks a geodetic target and delivers one
rectangular image per booking. It checks both principal ground sampling
distances, daylight, elevation, pointing and tracking limits, nominal disk
fit and optional caller-supplied cloud probability. Its electronics draw
idle power continuously. A collection adds power and a recorder input rate.

The [transceiver](transceiver.md) uses the same model registration for receive and transmit bookings.

### Adding a payload

Register model modules in the plugin application's `:mission_models` list
and path checks in `:mission_path_checks`. The registry indexes each stable
dotted id and its final segment. Both must be unique. A model can supply
`pair_screen/0` for sampled rejection and `discovery/0` for refined bounds.
Unknown bounds fall through to evaluation. Use `payload!/1` for hardware
validation and the [mode callbacks](attitude_planning.md#payload-loads)
for dynamic resources.

Under shared demand the site id names one service budget in seconds.
Repeated service across spacecraft draws on that budget. Give independent
services distinct site ids, even at identical coordinates. Reuse across
different models in one shared budget raises an error.

## Optional attitude planning

The separate [attitude-planning path](attitude_planning.md) adds explicit initial
orientation, full pointing profiles and kinematic transition checks. The original
reference command retains its fixed-separation policy. The attitude path is not
an actuator/achieved-attitude model or a screen for transition keep-out constraints.

## Planning limits and next work

Windows span only consecutive eligible samples with bounded gaps. Isolated
samples cannot support positive-duration service. Constraints may fail between
samples; there is no root finding or continuous feasibility certification.
The optional [resolution-study path](resolution_studies.md) refines observed
transition brackets and compares fixed-lookback rates and numerical resolutions.
The original reference command keeps its sampling policy unchanged.

Tracking rates are secant estimates between pointing vectors. The first sample
without a sufficiently close predecessor fails the rate check. Neither an
initial acquisition nor the slew between two activities is verified.

The ordinary scheduler greedily orders candidates by request value and fits one continuous
activity per request on one asset. It enforces asset separation in seconds and
non-replenishing declared budgets. Separation is an assumption, not a computed
slew time. It cannot partially fulfill requests,
model simultaneous payload operations, guarantee optimality, or repair a running
plan. Predicted sample metrics belong to their samples, not an integrated delivery
estimate over the selected interval.

Before operational use, independently validate geometry and optics, refine
window boundaries, add actual attitude/power/thermal constraints, compare against
trusted ephemeris tools, and obtain real spacecraft and service requirements.
The [trade-study runner](trade_studies.md) now sweeps altitude, node time, mirror
area, tracking limits and service requirements through these interfaces. It
includes an independently checked baseline for matched-input J2 propagation and
sampled geometry. Optics, attitude and operational behavior remain unvalidated.

## Verification record

Validation for this slice: `mix test.fast` passed 5,105 tests (1,127 integration/
exhaustive tests excluded). The focused analysis tests passed all 17 cases and
the new CLI integration tests passed both cases. Both documented CLI commands
were also exercised. Independent review findings about cone/horizon validity
and malformed model preparation were resolved and regression tested.

Focused tests cover analytic reflection direction, power/footprint conservation,
inverse-square irradiance, nadir camera geometry, eclipse/daylight/throughput
rejection, provider coverage, a second body, SSO node rate, missing samples,
resource exhaustion, conflicts/separation, deterministic replay, and both complete
reference runs. These are primarily internal consistency checks. The separately documented
[Orekit baseline comparison](trade_studies.md#independently-checked-baseline) adds
scoped external numerical evidence for one trajectory and its geometry; it
does not validate service delivery or flight operations.
