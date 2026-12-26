# Geometry-derived solar generation

The battery model can use body-fixed or articulated solar panels instead of a supplied
charging time profile. Panel incidence uses the complete body-to-inertial
attitude at every resource midpoint, including activities, maneuvers and terminal
holds. Spacecraft shadow uses an explicitly selected cylindrical point-Sun or
spherical finite-Sun model. Both runnable studies select finite Sun. Hardware parameters and irradiance remain declared
assumptions; this is analysis support, not spacecraft validation.

For string mismatch and bus architectures, see [electrical operating points](#electrical-operating-points).
For SOC reserve, voltage cut-off, charge taper, heat and ageing, see the
[equivalent-circuit battery](battery_equivalent_circuit.md).

## Runnable studies

```sh
MIX_ENV=test mix orbital.mission.attitude \
  --study priv/studies/illumination_solar.json --output-dir tmp/solar

MIX_ENV=test mix orbital.mission.attitude \
  --study priv/studies/solar_eclipse.json --output-dir tmp/solar_eclipse
```

The short 250-second illumination study retains the north request at +61 through
+81 seconds. It uses a synthetic 2 m² panel along body +X, panel efficiency 0.3,
bus efficiency 0.9 and fixed irradiance 1,361 W/m². Its battery starts at 35 Wh,
with 50 Wh capacity and 8 Wh reserve. These storage inputs differ from the
previous declared-power example; the two studies are not a controlled hardware
comparison. The 10-, 2- and 0.5-second resource cadences yield approximately
25.79200/25.82334/25.82207 Wh final energy, with a 0.03134 Wh spread.
The minimum-state energy range is 22.87357–22.90491 Wh. All support the declared
reserve. No contact is discovered in this short example under its search policy.
Zero-power samples can result from the panel pointing away from the Sun.

The 6,000-second study uses a separate synthetic **noon** sun-synchronous orbit to
exercise eclipse entry and exit, rather than assuming the short reference arc
contains them. It starts at 1,000 Wh, with 1,200 Wh capacity and a 100 Wh reserve.
It selects no service activities. Its path policy deliberately uses only a
permissive inertial angular envelope so that the case isolates solar-resource
behavior; it does not inherit the short study's Sun/limb/beam exclusion rules and
is not a Reflect operations reference plan. Both orbit and Sun direction use the
existing checked state/environment adapters.

| Resource cadence | Final battery Wh |
| --- | --- |
| 60 s | 1094.04510 |
| 20 s | 1094.04424 |
| 5 s | 1094.04432 |

The shared search finds outer contacts at about +1461.78223/+3599.64355 s
and total-shadow contacts at +1470.52246/+3590.91309 s. Each final bracket is
0.009765625 s wide relative to the runtime state source. No antumbra contact is
discovered in this case. The final-energy spread is about 0.00086 Wh, compared
with approximately 1.01422 Wh in the previous binary-shadow, midpoint-only
example. This compares numerical sensitivity, not a controlled physical truth.

Contact bracket endpoints and estimates partition every integration cadence.
Power still uses midpoint quadrature, including within penumbra. Root brackets
do not bound integrated-energy error, nor does cadence agreement validate the
hardware inputs. Orbit integration/output controls and power cadences remain
independent.

## Source model and inputs

Set the battery's `generation` configuration to:

```json
{
  "kind": "solar_array",
  "shadow_model": "finite_sun",
  "solar_radius_km": 695700,
  "event_search": {
    "max_check_step_s": 20,
    "time_tolerance_s": 0.01,
    "max_iterations": 64,
    "max_evaluations": 100000
  },
  "solar_irradiance_w_m2": 1361,
  "bus_efficiency": 0.9,
  "panels": [
    {
      "id": "array",
      "area_m2": 2,
      "efficiency": 0.3,
      "normal_body": [1, 0, 0]
    }
  ]
}
```

The model accepts 1–32 panels with unique IDs. Each normal is normalized in body
axes. The Hamilton active body-to-inertial quaternion rotates that direction into
the asset's declared inertial frame. For a panel with rotated unit normal `n` and
unit direction `s` toward the Sun:

```
incidence = max(0, dot(n, s))
panel_bus_w = irradiance_w_m2 * area_m2 * incidence
              * panel_efficiency * bus_efficiency * sunlight_factor
```

Sum the single-sided panels. Opposed panels represent separate surfaces; the back
of one panel does not implicitly produce power. The battery subtracts loads from
this bus power, then applies its own charge/discharge efficiency to the remaining
storage flow. Panel, bus and battery efficiencies each apply once at their
respective boundaries.

The reference environment interpolates the geocentric Sun position in km.
A direction-only environment takes an explicit positive `solar_distance_km`
when the shadow or irradiance calculation requires range. Each configuration
has one range source. Shared occultation geometry
computes apparent angular radii and uniform angular-disk overlap, distinguishing
sunlight, penumbra, umbra and antumbra. `sunlight_factor` is its visible fraction.
The panel normal uses the spacecraft-to-Sun center ray. Multiplying disk-area
fraction by center-ray cosine is a separable approximation, not a projected
finite-disk radiance integral, especially near a panel's 90-degree incidence edge.

For the optional `cylindrical_point_sun` model, omit solar radius and event-search
fields. Its binary factor is zero for anti-sunward positions inside
the cylindrical body shadow and one otherwise; exact model tangency is sunlight.
It retains midpoint-only shadow sampling. The reported cylindrical shadow margin
is `max(dot(r,s), norm(r-dot(r,s)*s)-body_radius)` in km; for finite Sun this is a
legacy diagnostic, not a contact margin or physical uncertainty bound.

The scene explicitly supplies the spherical body, inertial frame, time scale,
Sun-direction provider and finite environment coverage. The solar model captures
body radius, frame, scale and environment/source metadata in assumptions.
For fixed irradiance use `solar_irradiance_w_m2`. To scale the normal-incident
flux with distance, replace this field with
`{"irradiance":{"kind":"inverse_square","reference_irradiance_w_m2":1361,"reference_distance_km":149597870.7}}`.
Flux equals the reference value times the squared ratio of reference distance
to spacecraft–Sun distance. Panel incidence uses the same center ray. The
cylindrical shadow remains the parallel-ray approximation.

Known finite environment-coverage edges are integration boundaries. A step
outside them is unknown, even if its midpoint alone would fall inside coverage.
A missing scene, missing finite coverage declaration, out-of-coverage source, or
explicit `null` panel/irradiance/efficiency parameter is unknown, never guessed as
zero generation. Configuration fields are strict. Invalid frames, epochs,
parameters or provider failures remain errors. Unknown propagation leaves a null
final state and an explicit uncovered suffix, as with other resource models.

## Articulated panels

Omit `drive` for a fixed panel. To give a panel its own drive, add a block
like this one to the panel object. The normal points along body +X at zero
angle. The outer axis points along +Y and positive rotation turns +X toward −Z.

```json
{
  "id": "wing",
  "normal_body": [1, 0, 0],
  "area_m2": 2,
  "efficiency": 0.3,
  "drive": {
    "joints": [{
      "axis_body": [0, 1, 0],
      "min_deg": -170,
      "max_deg": 170,
      "max_rate_deg_s": 1,
      "max_accel_deg_s2": 0.2,
      "initial_deg": 0,
      "park_deg": 0
    }]
  }
}
```

The drive starts at rest at the horizon start. Travel is finite and may span
multiple revolutions. Each joint has strictly positive speed and acceleration
limits. The initial and park angles must lie within travel. A single hinge
requires a perpendicular component of the unit normal of at least 1e-9.
For a second
joint, append another object to `joints`. Its zero-angle axis is perpendicular
to both the outer axis and the zero-angle normal (absolute unit-vector dot
product at most 1e-9). The inner axis moves with the outer joint. Forward
rotation applies the inner rotation to the normal first.

The default is Sun tracking even in eclipse. Set `generation.array_commands`
to a map keyed by panel ID, such as
`{"wing":{"kind":"track","offset_deg":[5]}}`. A mode can override a panel's
command with the same `array_commands` map alongside `power_load_w`. A
hand-written drive can also set its own `command`. The generation map takes
precedence over that default. Angles are ordered from the bus outwards.

| Command | Behavior |
| --- | --- |
| `{"kind":"track"}` | Track the center ray within travel. Optional `offset_deg` adds one feather angle per joint before clamping. |
| `{"kind":"hold"}` | Brake to rest, then stay at the stopping angle. |
| `{"kind":"park"}` | Move to each joint's park angle. |
| `{"kind":"fixed","angles_deg":[20]}` | Move to an explicit in-range setpoint per joint. |

For one axis `a`, subtract the axial component from the zero normal to get
`u`. With unit Sun ray `s`, the free optimum is
`atan2(s · (a × u), s · u)`. Choose the nearest reachable winding, or the
stop with the greater cosine. An axial cant is retained. When the amplitude
of this sinusoid is below 1e-12, the joint brakes to rest. This follows the
[projected Sun geometry and parallel-axis hold convention](https://hanspeterschaub.info/bskOlderDocs/bsk_2_6_0/Documentation/fswAlgorithms/effectorInterfaces/solarArrayReference/solarArrayReference.html).

For two axes, solve azimuth and elevation including the zero normal's
elevation bias. Choose the reachable branch with the smallest sum of absolute
joint moves. If neither branch fits, solve the one-axis problem on each of
the four edges, including their ends. At the pole (equatorial ray norm below
1e-12), brake the outer joint and solve the inner joint alone.

The mathematical solve maximizes cosine. When no optimal winding or branch
fits, the executed command favors the smallest move among stops or edge
solutions within 0.01 cosine of the best. This applies at every travel width.
For example, jitter between +179° and −179° on a ±170° hinge need not
trigger repeated 340° reversals. Once the optimum re-enters travel on the
opposite side, the drive must wind back.

### Guidance and energy

**The resource cadence also controls guidance.** Each actual integration
interval, shortened by phase and eclipse boundaries, uses its predicted
midpoint ray and attitude to set a target for the interval. The joint starts
from the preceding endpoint angle and velocity. It accelerates, coasts if
needed, brakes and rests. The direction of acceleration depends on the
target relative to the natural stopping position, so a reversal can first
carry the joint away from its target. The [trapezoidal speed profile](https://modernrobotics.northwestern.edu/nu-gm-book-resource/9-1-and-9-2-point-to-point-trajectories-part-2-of-2/)
has continuous position and velocity. Acceleration can jump at switches.
Only the achieved midpoint normal enters the cosine calculation. No load,
reaction torque, flexibility or deployment model is inferred
from the drive.

Changing cadence changes the simulated drive and the energy quadrature.
Each level replays from the declared initial state. All configured levels
must support a booking. A coarse rejection can end a trial early. Reused
prefixes carry full joint state and depend on the drive, cadence, modes,
phase clocks and shared contact mesh. A proposal can certify the remaining
[stationary hold](#terminal-hold-reserve-certificate) after replaying its
actual joint history. The fixed-pose phase transfers and truncated energy
screen still decline because they lack that history.

Full reports give each interval's endpoints, midpoint panel normal, signed
incidence cosine, joint angles, rates, accelerations and unrestricted ideal
cosine. Compact reports keep the nominal step, maximum requested interval
and per-panel totals under `final_state.arrays`. The following quantities apply per panel.

- `ideal_j_m2` and `achieved_j_m2` integrate irradiance times visible fraction
  times the positive part of the respective cosine. The ideal retains the
  mounting geometry and ignores commands, stops and actuator limits.
  `cosine_loss` is one minus achieved divided by ideal, or null for zero ideal.
- `travel_s` counts intervals when a stop or clipped offset leaves the target
  more than 1e-6 below ideal in positive cosine, including any loss from
  choosing a nearer stop. `lag_s` counts intervals when the achieved positive
  cosine falls more than 1e-6 below the commanded target's positive cosine
  on the same midpoint ray. Motion alone costs no time in either category.
  `joint_limited_s` counts
  their union. `singular_s` and `commanded_s` identify singular tracking and
  explicit hold, park, fixed or nonzero feather commands. These durations
  overlap and include eclipse. They assign the full interval to the sampled
  condition.
- `peak_rate_deg_s` and `peak_accel_deg_s2` include switches between samples
  and take the largest absolute value across the drive's joints.

In a 250 s example with a 50 Wh battery, 35 Wh initial charge, 24 Wh reserve
and a 20 s target-following activity, the fixed and held panel miss the
reserve during the proposed service. Tracking with a 5°/s, 1°/s² drive admits
one booking. Results for that booking illustrate the cadence sensitivity.

| Maximum step (s) | Final Wh | Minimum Wh | Minimum charge (%) | Cosine loss | Joint-limited s |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 60 | 34.013 | 25.995 | 51.99 | 0.3565 | 146.13 |
| 20 | 32.960 | 25.909 | 51.82 | 0.4263 | 166.13 |
| 5 | 34.336 | 26.575 | 53.15 | 0.3615 | 156.13 |
| 1 | 34.275 | 26.616 | 53.23 | 0.3652 | 158.13 |
| 0.25 | 34.296 | 26.609 | 53.22 | 0.3640 | 157.63 |

The [replay test](../../../orbital_bench/test/orbital/bench/plan_validation/articulated_arrays_test.exs)
constructs this case from the short study above. The last two levels differ
by 0.0211 Wh in final energy. The spread is non-monotone. The slews into
and out of service take the ideal angle through the travel gap twice.
At the start of service in the 5 s run the panel is still near +69° while
the optimum is near −146°. The panel faces away from the Sun during service
as it winds back, explaining much of the loss.

### Terminal hold reserve certificate

A compact proposal with a single battery may finish its last inertially
stationary hold with a lower bound. The same check applies to an idle
timeline consisting of one such hold. An unbooked spacecraft can therefore
publish a bounded level with a null final state in the final resource report.
Each cadence starts from its own
exact state. Activities, maneuvers and the initial part of the hold still
run on their original grids. Booked spacecraft receive a separate exact
final replay. Full traces, multiple resources, cylindrical shadow and
unsupported inputs keep ordinary replay.

The reference adapter encloses all spacecraft-to-Sun directions using the
interpolated Sun chord and a bound on spacecraft distance from the origin.
For a tracking hinge the native solver bounds the direction of the projected
ray over this cone. A possible travel gap or multiple windings widens the
range to include both stops before applying the commanded offset and
clamping. Two-axis tracking needs a single interior solution throughout the
cone. Ambiguous branches, singular tracking directions and poorly conditioned
motion fall back to sampling. Park and fixed commands supply their own goals.
A hold command brakes toward the natural stopping point.

For a joint with angle `x`, signed rate `v` and acceleration limit `a`, let
`p = x + v × |v| / (2a)`. During acceleration and coast, `p` moves toward
the target. During braking it stays fixed. The angle stays between the
extremes of the incoming angle, stopping point and target, including during
a reversal. After each exact interval the solver checks that both `x` and
`p` lie in the interval enclosing all possible goals. Once every joint
passes, repeated retargeting preserves that enclosure at endpoints and
midpoints. The reported box includes a roundoff allowance for the remaining
updates.

The normal at the box center can rotate by at most the sum of the joint
half-widths. Adding that angle and the Sun cone radius to the center
incidence angle gives a lower cosine after clipping at zero. The calculation
uses maximum Sun distance, panel areas, array input clipping and bus
efficiency. Only fully illuminated runs shortened at both ends by the
midpoint allowance receive generation credit. Possible penumbra receives
zero. Starting at the exact enclosure energy, the battery integrates loads,
charge limits, efficiencies and capacity clipping in chronological order.
The maximum load must fit the discharge rating. The lower minimum after
roundoff must exceed reserve. An inconclusive result resumes exact replay
at the next original tick, without moving the phase clock.

A supported model with at least one bounded level reports
`certified_by_terminal_bound`. Its bounded levels carry a
`terminal_hold_lower_bound` reserve certificate with the enclosure epoch, transient duration,
exact energy there, panel boxes and cosine floors, credited sunlight,
midpoint erosion, roundoff allowance and lower minimum and ending Wh.
The exact prefix ends at `evaluated_through_s`. The level has no sampled
extrema for the whole horizon and `final_state` is null. A bound never
becomes a replay checkpoint. For verification, setting the
`orbital_mission_analysis` application option `audit_terminal_bounds` to
`true` runs every skipped interval and checks joint containment, positive
midpoint cosine, minimum charge and ending charge against the certificate.

### Installation and replay

For catalog-backed hardware, add the [drive instance](../../../orbital_components/priv/examples/drive_instance.json)
to the design's `instances` and add `"drive":"motor"` beside the panel mount's
`normal_body`. Each drive has quantity one and serves exactly one installed
panel. The record supplies joint count, travel, speed and acceleration.
The drive mount supplies the ordered axes, initial and park angles. Use
`policy.array_commands` in the operating conditions for a command map.
See [linked thermal surfaces](thermal_resource.md) for absorbed heat.

Rebuild the optional platform library with
`packages/orbital_mission_analysis/native/platform/build` and load ABI 11 on
each worker. Compact finite-Sun replay batches supported stationary poses
and constant-acceleration motion. Activity laws and unsupported intervals
use scalar evaluation. The independent checker reconstructs normals from
saved angles and attitude and checks power and heat. It does not regenerate
the ephemeris or prove optimal guidance.

## Electrical operating points

Use the optional `electrical` block to study direct energy transfer (DET) at a
fixed regulated voltage or on a [battery bus](#unregulated-battery-bus), or a
maximum power point tracker (MPPT). With this
block, omit `bus_efficiency`, `max_array_input_w` and all rated temperature,
age and loss fields. Each panel keeps its area, normal and optional drive.
Replace its `efficiency` and `rating` with `strings`. The area describes the
incident-power evidence. Cell count sets the electrical scale. The installer
must check string fit unless [structural geometry](#structural-shading) supplies the active rectangles.

From `packages/orbital_mission_reference`, this example assembles a generation
map suitable for either storage model.

```elixir
alias Orbital.MissionReference.Design.SolarCell
record = File.read!("../orbital_components/priv/examples/solar_cell.json") |> :json.decode()
string = %{"channel" => "wing", "cells_per_group" => 8, "count" => 48,
           "mask" => [1, 1], "temperature_k" => 353, "harness_ohm" => 0.08,
           "blocking_v" => 0.35, "bypass_v" => 0.5}
panel = %{"id" => "front", "normal_body" => [1, 0, 0], "area_m2" => 2.4,
          "strings" => [string]}
channel = %{"id" => "wing", "kind" => "mppt", "min_v" => 10, "max_v" => 60,
            "tracking_efficiency" => 0.99, "conversion_efficiency" => 0.9}
light = %{"shadow_model" => "cylindrical_point_sun", "solar_irradiance_w_m2" => 1361}
generation = SolarCell.configuration!(record, %{"panels" => [panel], "channels" => [channel]}, light)
```

For regulated DET replace the channel with `%{"id" => "wing", "kind" => "det_bus",
"bus_v" => 29.887, "conversion_efficiency" => 0.9}`. At 353 K and 1361 W/m²
the fresh 16-cell string has a peak near 32.762 V. At the example fluence of
10¹⁵ equivalent 1 MeV electrons/cm² its peak moves to about 29.887 V. Set
`"fluence_1mev_e_cm2" => 1.0e15` in the study to select this second condition.
The assembler requires an exact fluence match. Bus voltage is prescribed even
with circuit storage. The battery's separate charge and discharge regulators
isolate the pack terminal voltage.

The [booking comparison](../../../orbital_bench/test/orbital/bench/plan_validation/electrical_array_test.exs)
uses the same wiring at a fixed cold 235 K, a 2 s cadence and a tracker window
of 0–80 V in the 250 s illumination study. With an 8 Wh reserve both can
schedule the activity. Minimum charge with service is 22.856 Wh on MPPT and
22.654 Wh on DET. At 22.75 Wh reserve only MPPT admits it. This is a
controlled cold-temperature case. The short study does not cross an eclipse.

### Cell and environmental assumptions

The [synthetic record](../../../orbital_components/priv/examples/solar_cell.json)
represents a lumped multijunction cell at 301 K and 1361 W/m² under AM0.
Its reference 1.225 W peak over 30 cm² gives about 30% efficiency. The sampled
curve and Isc, Voc, Imp and Vmp are synthetic consistency checks. Obtain
parameters for hardware from conditioned I–V measurements or an external
[datasheet fit](https://pvlib-python.readthedocs.io/en/stable/reference/generated/pvlib.ivtools.sdm.fit_desoto_batzelis.html).
Convert module parameters to the cell basis and check the predicted curve and
temperature slopes against independent data before use.

A direct configuration supplies `electrical.cell` (the quantities in
`Electrical.units/0`, with `iam_b` defaulting to zero), `electrical.channels`,
optional `transmission` in [0, 1] and optional `radiation` with
`fluence_1mev_e_cm2`, `il_remaining` and `voc_remaining`. These last two factors
multiply reference photocurrent and open-circuit voltage before temperature
translation. Optical transmission reduces irradiance separately. Assumptions
report the combined remaining Isc, Vmp and Pmp under `panel_ratings` at the
reference temperature and incident flux, before masks and wiring.

The [single-diode equation](https://pvpmc.sandia.gov/modeling-guide/2-dc-module-iv/single-diode-equivalent-circuit-models/)
uses junction voltage `u = Vcell + I Rs`. With `ΔT = T − Tref`, apply
[De Soto scaling](https://pvpmc.sandia.gov/modeling-guide/2-dc-module-iv/single-diode-equivalent-circuit-models/de-soto-five-parameter-module-model/)
to the photocurrent, diode voltage scale and shunt conductance. The saturation
current instead closes the specified linear Voc law at reference flux.

```text
L = ILref + alpha_IL ΔT             U = Vocref + beta_Voc ΔT
a = aref T / Tref                   I0 = (L − U / Rsh_ref) / (exp(U/a) − 1)
I = (G/Gref) (L − u/Rsh_ref) − I0 (exp(u/a) − 1)
```

Series resistance is fixed. The photocurrent slope can differ from the
short-circuit slope. The operating temperature and group irradiance must lie
within `min_k..max_k` and `0..max_w_m2`. An excursion returns unknown.
Zero light supplies no current. The effective irradiance G multiplies the
incident flux, visible fraction, transmission and group mask by
`max(0, (1 + b) cos θ − b)` using the achieved normal. This projected
[angular response](https://pvpmc.sandia.gov/modeling-guide/1-weather-design-inputs/shading-soiling-and-reflection-losses/incident-angle-reflection-losses/ashrae-iam-model/)
cuts off at cosine `b/(1+b)` and is approximate near grazing incidence.

### Wiring and limits

An array supports one cell technology, 1–8 channels and 1–16 string types
total. A type represents 1–10,000 identical parallel copies on one panel.
Its mask lists 1–8 series groups of 1–256 cells each. Each entry gives the
fraction of light transmitted to that group. For example, `[1, 0.2]` shades
the second group by 80%. Split a type into two counts to shade only some
copies. Static masks move with the panel. A fixed bypass drop bounds each
group's negative terminal voltage. A completely dark group drops the bypass
voltage for positive current. The series harness loss is I²R and the blocking
diode prevents reverse flow even when its forward drop is set to zero.

[Series groups share current and parallel strings share voltage](https://pvpmc.sandia.gov/modeling-guide/3-dc-array-iv/).
Different channels track independently. The solver brackets roots and uses
Newton steps inside the bracket. It collapses uniform groups. For mismatch it
splits the voltage window at all bypass transitions and string cutoffs.
Between transitions the current is decreasing and concave, so power is
concave at nonnegative voltage. The search compares the stationary points and
edges of every interval. Global tracking is optimistic for controllers that
can settle on a local peak.

For regulated DET and MPPT, each channel in `generation_evidence.channels` reports available voltage and
current before shunting. Tracking loss reduces available watts first. The
optional `max_input_w` and DET `max_current_a` cap accepted input. Conversion
efficiency then applies, followed by optional `max_output_w`. Tracking loss,
input clipping, conversion loss, output clipping and bus watts sum to available
power. The model does not infer post-shunt voltage or current. Battery
curtailment occurs downstream. Full traces also give the unrestricted channel
peak. `parallel_mismatch_w` compares that peak with the sum of independently
tracked string peaks, each including its own mask and harness.
`operating_point_loss_w` is the additional loss from the fixed bus or tracking
window before tracking and conversion efficiency.

Replace a string's `temperature_k` with `temperature_node` to sample a
[thermal network](thermal_network.md) at interval start. Set its
`battery_resource_id` even without heaters. The link is one-way. Choose
effective absorptance for the thermal study. Exported power is not subtracted
automatically and shunt heat is not deposited. The model omits spectral and
junction mismatch, reverse breakdown, hot spots and controller
dynamics.

Compact fixed-panel replay batches stationary and moving spacecraft attitudes
with either battery model on platform ABI 11. Articulated and network-paired
electrical arrays use scalar replay. Exact prefixes remain available.
Route and idle reserve certificates can credit fixed panels with static masks
and fixed temperatures. They check peak irradiance against the cell envelope
and require increasing current with irradiance throughout it. Each stationary
phase reports minimum cosines and a conservative bus power per channel.
Moving phases receive zero credit. With fixed temperature and
no drives the energy screen can replay the actual electrical model from an
upper bound on stored Wh. The screen declines circuit and linked models. Reduced
energy handoffs and the independent plan checker do not support this variant.

### Structural shading

Use the electrical installation in `SolarCell.configuration!/3` to place the
active cells and any opaque structure. The catalog cell describes the diode.
Its installation supplies the geometry. The separate rated-panel mount only
specifies directions and cannot locate shadows. Starting with the example above,
the following adds a small mast and lays out all 48 copies on a fixed panel.

```elixir
wiring = Map.merge(string, %{
  "groups_m" => [[-0.4, -1.2, 0, -1.15], [0, -1.2, 0.4, -1.15]],
  "cell_grid" => [8, 1], "copy_pitch_m" => [0, 0.05]
})
installed = Map.merge(panel, %{
  "origin_body_m" => [0, 0, 0], "in_plane_body" => [0, 1, 0],
  "outline_m" => [-0.4, -1.2, 0.4, 1.2], "strings" => [wiring]
})
mast = %{"id" => "mast", "frame" => "body", "shape" => "box",
         "center_m" => [0.25, 0.43, 0], "axes" => [[0, 1, 0], [0, 0, 1]],
         "size_m" => [0.08, 0.06, 0.12]}
design = %{"panels" => [installed], "channels" => [channel],
           "structure" => [mast], "group_illumination" => "minimum_cell"}
search = %{"max_check_step_s" => 2, "time_tolerance_s" => 0.001,
           "max_iterations" => 64, "max_evaluations" => 100000}
generation = SolarCell.configuration!(record, design, Map.put(light, "event_search", search))
```

In a direct generation map, place `structure` and `group_illumination` alongside
`electrical`. Omit both and all geometry fields to retain static masks alone.
An empty structure list still makes each other panel an opaque two-sided plate.
Linear and rated arrays reject structure.

* Use metres. The zero-angle panel origin and unit u direction are in body
  coordinates. The unit v direction is normal × u. Each joint needs a
  `pivot_body_m` on its zero-angle axis. Both inner axis and pivot follow
  the outer joint. Set an object's `frame` to a panel ID to express its
  points and directions in that panel's moving (u, v, normal) coordinates.
  The reserved frame name `body` uses the spacecraft coordinates directly.
* Supply up to 32 objects with unique IDs. Boxes and plates take two
  orthonormal axes and a center. Box depth follows the cross product.
  A `plate` takes two side lengths. A `cylinder` takes `base_m`, unit
  `axis`, `length_m` and `radius_m`. All dimensions are positive.
* Rectangles use [u min, v min, u max, v max]. Give one active rectangle per
  mask entry in series order. Copy k starts at k times the pitch, counting
  from zero. All copies must fit the outline without overlapping and their
  total active area must fit `area_m2`. At most 64 string copies are installed
  across all panels. The two positive grid counts multiply to
  `cells_per_group`. Cells tile the rectangle without gaps. Separate
  rectangles can have gaps.
* The parallel center ray is independent of the Earth's disk occultation.
  Each solid is clipped to the front of the receiver before projection.
  [Half-plane clipping](https://doi.org/10.1145/360767.360802) subtracts
  overlapping silhouettes only once. A coplanar plate contributes nothing.
  Cylinders use an enclosing regular prism with 16, 32, 64, 128 or 256 sides.
  The first N giving radial excess r(sec(π/N) − 1) within the target is
  selected. The target defaults to 0.1 mm. To trade accuracy for speed, set
  `max_radial_excess_m` on a cylinder to a positive value up to 10% of its
  radius. The 256-side cap takes precedence even when the target is missed.
  Assumptions record N and actual excess. Grazing incidence can
  magnify this distance, so it gives no universal fraction tolerance.

The electrical solver multiplies each static mask by the minimum cell lit
fraction (`minimum_cell`) or their mean (`area_average`). For a one-cell
bypass group these agree. For larger groups use the minimum for conservative
regulated-power checks. At fixed current and conditioned temperature, write
the required illumination as
`f(u) = (I + I0 (exp(u/a) − 1)) / (IL − u/Rsh)`. Below the pole, on the
nonnegative solution branch, both factors (numerator and reciprocal
denominator) are nonnegative, increasing and convex. The inverse junction
voltage is increasing and concave. The series resistance drop is fixed.
Consequently n times the voltage at the minimum bounds the cell sum below,
and n times the voltage at the mean bounds it above. The bypass clamp,
series and parallel composition, fixed-voltage DET and maximization over the
MPPT window preserve this order. This assumes the validated envelope,
IL·Rsh > Voc > 0 and the model's dark-cell bypass convention. It brackets
the tiled-cell model for the chosen silhouettes, excluding reverse breakdown,
spectral mismatch and hot spots. For one dark cell among eight with the next
group lit, independent per-cell inversion gave 9.348 W at peak versus bounds
9.348–17.487 W. At 28 V it gave zero versus bounds 0–12.956 W.

On a battery bus, increasing array current at every voltage cannot increase
the first feasible discharge current at identical pack state, served load and
latch. This says nothing about the shortfall maximum or different shedding
decisions. Neither rule certifies reserve, SOC or thermal history. Structure
disables energy screens, fixed-pose floors, reserve certificates and reduced
handoffs. Linked temperature and battery heat still affect replay. Absorbed
sunlight on thermal surfaces remains unshaded. Structural penumbra, diffuse
light, reflections, deployment and interpenetrating hardware are excluded.

Both Earth shadow models require `event_search` with structure. Each attitude
segment is scanned for changes in positive shadow area on any active rectangle
per panel. Bisection adds the estimated contact to every resource's mesh.
Driven panels keep the original midpoint command for each parent interval,
including through eclipse. The child intervals evaluate its achieved motion.
Each level records `structural_contacts` with lower and upper bracket and
estimate in seconds. Search exhaustion gives unknown. Short grazes or a pair
of transitions between checks can escape detection. Use continuous pointing
and avoid grazing incidence. The mesh locates panel entry and exit, leaving
individual cell and bypass changes to cadence refinement.

Full samples give `shadowed`, `active_lit_fraction` and `string_copies`
with zero-based indices and per-group `area_fraction`, `minimum_cell_fraction`
and `effective_mask`. Battery state accumulates `shadowed_s` by panel,
only while the Earth-shadow model gives a positive visible fraction.
At zero visibility the structural flags clear, overlap contributes no
duration and geometric transmission is reported as unity. The static masks
still apply to zero irradiance. A visibility change can therefore mark a
structural contact if an obstruction overlaps the array at that time.
The fixed-panel native batch commits shadow duration only with battery state.
For a constant hold with a certified finite-Sun trajectory it checks up to
8,192 interior epochs together. The original check grid, scalar endpoints and
bisection remain unchanged. This preserves the bracket even when the next
phase owns the right endpoint. An unsupported pose, trajectory or budget
falls back to scalar checks.

At each check epoch the kernel subtracts the centre of a certified spacecraft
position ball from the interpolated Sun position. The reference screening
adapter constructs these balls from the same anchor states and acceleration
bound used for the trajectory reconstruction. Each ball covers a quarter of
an anchor interval, including the next stored position at the right endpoint
of the final quarter. A gap in coverage requires an exact probe.
If the ball radius is
*r* and the resulting distance is *d*, normalization changes the ray by at
most `2r/d`. The kernel allows `3r/d + 1e-10` per component after the two
rotations, covering frame tolerances and roundoff. When the entire interval
faces away from the Sun, the panel is clear. Otherwise the denominator must
stay above `1e-12` before the kernel bounds both projection slopes. Since
each clipped vertex has nonnegative height, projecting the slope endpoints
bounds its coordinates. If all vertices of each obstacle are outside the
active bounds on a common side for that obstacle, no rectangle can overlap
it, even in full sunlight. Any ambiguity requires an exact probe. The
kernel never infers positive shadow area from overlap of bounding boxes.

`shadow_search_samples` counts logical evaluations, including checks proved
clear. This keeps the search and resource limits and replay admission charges
unchanged. `shadow_grid_samples` counts batched checks, of which
`shadow_grid_clear` needed no spacecraft sample. Subtract the latter from
the logical count to obtain the number of physical probes. Planning scopes
that count individual callbacks and workers with shared budgets continue
to use the scalar search.

During replay the kernel reuses polygon, layout and electrical buffers
within a batch. It merges equal masks in first-seen order and reevaluates
the IV curve at the actual irradiance. At a fixed bus voltage it can rule
out bypass transitions using the open-circuit voltage bounds. For two
conducting groups only the smaller transition current is needed. Ambiguous
comparisons use the full calculation. MPPT and direct battery operation
retain their variable-voltage sweeps. No transmission or temperature bins
are used.

The release test in [the native electrical solver](../../native/platform/src/electrical.rs)
checks 50,000 seeded string configurations. It compares fixed-voltage current
with the full curve at each transition, cutoff and finite lower bound,
including the adjacent floating-point voltages and a random operating point.
It also checks the reused open-circuit and bypass calculations against
independent evaluations for each group. To reproduce it, run
`cargo test --release --locked seeded_string_sweep` in `native/platform`.

#### Reserve and contact examples

The [synthetic test](../../test/orbital/mission_analysis/resource/shadow_test.exs)
uses one 16-cell string, two eight-cell bypass groups on opposite halves of
a square metre and a 0.5 × 1 m plate 1 m above it. At normal incidence,
1,361 W/m² and 301 K, a one-hour hold draws 11 W from a 20 Wh initial
charge with unit efficiencies, 30 Wh capacity and 18.5 Wh reserve.

| Plate center u | Reduction | MPPT W | Final Wh | Reserve |
| --- | --- | ---: | ---: | --- |
| 0.25 m | Mean | 9.348 | 18.348 | Violated |
| 0.50 m | Mean | 9.563 | 18.563 | Supported |
| 0.50 m | Minimum | 0 | 9 | Violated |

As a full-cover sanity check in the [cold-wing mission fixture](../../../orbital_bench/test/orbital/bench/plan_validation/electrical_array_test.exs),
a 0.9 × 2.5 m cover 1 mm above the array changes the selected activity count
from one to zero at a 22.75 Wh reserve. The array and battery are unchanged.

The first placement bypasses an entire group. The second covers half of each
group, leaving at least one dark cell in each. This illustrates why the shadow
pattern matters, as in [NASA TM-106994](https://ntrs.nasa.gov/citations/19950023591).

For a 5°/s attitude sweep from −40° to 60°, the projected plate moves by
tan(angle) metres. Entry at −atan(0.5) and exit at 45° matched within 1 ms.
A driven wing with the same relative geometry and 5°/s² acceleration adds
0.5 s to both times. Transmission approaches unity on both sides of contact.
Power can jump when a bus changes branch or sheds a load.

| Midpoint step | Absolute Wh error without edges | With edges |
| ---: | ---: | ---: |
| 4 s | 0.000181 | 0.001560 |
| 2 s | 0.001060 | 0.000237 |
| 1 s | 0.000030 | 0.000063 |
| 0.5 s | 0.000035 | 0.000049 |
| 0.25 s | 0.00000534 | 0.00000420 |
| 0.125 s | 0.00000137 | 0.000000285 |

The 0.005 s reference with edges yielded 0.0590787446 Wh, differing from
the 0.01 s result by 2.19 × 10⁻⁹ Wh. Across this MPPT sweep the largest
adjacent power change at 0.0001 s was 0.000384 W near 11.7806 s. Local
refinement to 10⁻⁷ s reduced it to 3.84 × 10⁻⁷ W, consistent with continuous
power. The table includes residual quadrature error at interior cell and
bypass kinks. These are not mesh edges. Splitting at panel contacts changes
how local errors cancel and can increase total error at coarse steps.

The [offline ray caster](../../dev/shadow_reference.py) uses seed 8191 and
96 × 96 midpoint rays per cell. Only tiles crossed by a silhouette boundary
can disagree with exact coverage. A convex boundary crosses each internal
grid line at most twice, giving a conservative fraction allowance of 4/96
per silhouette, added for overlaps. The empirical regression threshold is
0.015 including the prism approximation. In 10,000 direction and angle
combinations the largest absolute differences were 0.00806 for boxes,
0.00813 for plates, 0.00723 for overlaps, 0.00608 for moving occluders and
0.00357 for a true circular cylinder. Coplanar plates gave zero. Rays from
posed cells on one- and two-joint receivers with displaced pivots gave
maxima of 0.00827 and 0.00499 for a body box, and 0.00833 and 0.00806
for a plate attached to the receiver, respectively.
The normal tests read 96 saved cases. To repeat the full comparison from
the repository root, run

```sh
uv run --with numpy python packages/orbital_mission_analysis/dev/shadow_reference.py --full > /tmp/rays.json
SOLAR_RAY_REFERENCE=/tmp/rays.json tools/test --only-changed orbital_mission_analysis -- test/orbital/mission_analysis/resource/shadow_test.exs
```

Set `SOLAR_SHADOW_TIMING=1` to include the fine power scan and scalar
timings. The same flag enables a [native timing test](../../../orbital_mission_reference/test/orbital/mission_reference/native_battery_test.exs)
with the platform library loaded. For 2,400 sunlit DET intervals with a
partially shaded 64-cell panel, median kernel time over three runs was
as follows for a box and a 0.5 m radius cylinder of the same extent.

| Obstruction | Sides | Kernel µs/interval |
| --- | ---: | ---: |
| Box | — | 5.48 |
| Cylinder, default | 256 | 57.39 |
| Cylinder, `max_radial_excess_m` of 0.001 | 64 | 20.42 |

At normal incidence with the cylinder axis through a corner of a 1 m square,
the 64-sided prism overestimates the true quarter-disk shadow fraction by
0.000158. Both implementations intersect a single large silhouette
with the four cell sides directly. The 256-sided prism still costs more to
project and clip than a box.

#### Refined fleet-day cost

This local measurement used eight assets, 32 sites and a 24-hour horizon
on an eight-core ARM64 laptop with OTP 29, Elixir 1.20.4 and release Rust
1.100. The [fleet benchmark](../../../orbital_bench/dev/benchmark_refined_fleet.exs)
used 30 s anchors and coarse scans, certified interiors and 40 s demand.
The shaded modes add a box above 48 strings with two eight-cell groups
each, using minimum-cell transmission. The table gives medians of three
sequential runs per mode, except for one run per build on the shaded
direct bus. Kernel time includes trial and booked replay.

| Mode | Before, s | After, s | Before, ns/interval | After, ns/interval |
| --- | ---: | ---: | ---: | ---: |
| Normal | 3.725 | 3.681 | 239.7 | 241.1 |
| Circuit | 34.207 | 34.407 | 457.0 | 456.7 |
| Regulated DET | 39.653 | 37.545 | 607.0 | 545.0 |
| Direct bus | 54.257 | 50.975 | 999.5 | 913.8 |
| Shaded DET | 108.120 | 47.016 | 2393.3 | 1083.5 |
| Shaded direct bus | 153.308 | 116.979 | 3539.6 | 2995.9 |

The shaded DET kernel cost 1.99× the unshaded DET cost, down from 3.94×.
Of 38,680,412 intervals, 38.92% had partially lit cells. Structural contact
search took 1.19 s, down from 14.12 s. Of 758,165 logical probes, 18,366 ran
in the scalar evaluator and 739,799 were batched. The geometry bounds
proved 451,174 of those batched checks clear, leaving 306,991 physical
probes overall. All 658 contact brackets and the fleet report digests
matched the baseline. These timings describe this installation and workload.

### Unregulated battery bus

In the electrical example above, replace the channel with
`%{"id" => "wing", "kind" => "battery_bus"}`. Use this kind for **every**
channel, choose `equivalent_circuit` storage and omit both pack converter
efficiencies. Keep the panel string layout. Each channel connects directly
to the same pack terminals, with no tracking window, prescribed voltage,
conversion efficiency or channel power or current clips. The string harness,
blocking diode and bypass drops still apply. An ideal continuous shunt
controls charging. See the [battery-bus equations and load priority](battery_equivalent_circuit.md#direct-battery-bus)
and the [unregulated DET topology diagram](https://ntrs.nasa.gov/api/citations/19950007168/downloads/19950007168.pdf#page=33).

**Reserve example.** The [electrical tests](../../test/orbital/mission_analysis/resource/electrical_test.exs)
hold one 16-cell string normal to 1361 W/m² at 301 K. It has a 0.08 Ω
harness and 0.35 V blocking drop. Eight 1 Ah battery cells in series start
at 60% SOC and 298 K. Each has 0.1 Ω series resistance, no polarization
branch and open voltage 3 + SOC in volts. A 28 W load runs for 360 s in
10 s steps. At the fixed 28 V set point the array supplies 13.305 W after
90% conversion. A second 90% discharge converter increases the pack demand
to 16.328 W. The regulated pack ends at **54.190%**, below the 55% reserve.
On the direct bus the string still operates near 28 V and the two conversion
losses disappear. The pack ends at **55.366%**. Other string lengths or
temperatures can move the pack voltage beyond the array knee and reverse
this advantage.

## Rated panels

Each panel can carry a `rating` object. Record the AM0 reference
temperature in K, reference irradiance in W/m² and the basis of its efficiency.
A cell-area efficiency requires the cell-to-assembly area fraction `packing`.
For an assembly-area efficiency, `included` lists any measured wiring or
mismatch losses already reflected in the rating. Applying either loss again
is an error. For installation-specific losses, provide sourced unit-one design
parameters `array_wiring` and `array_mismatch`. Each applies to every rated
panel and must be absent from both the selected hardware facts and the
measurement boundary. Wiring ends at the conditioner input. The conditioner clips the
sum of panel terminal powers before its bus efficiency applies.

| Quantity | Calculation |
| --- | --- |
| Temperature factor | `1 + gamma_pmp_per_k × (solar_array_temperature_k − reference_temperature_k)` |
| End-of-life factor | Product of the named remaining-power factors |
| Effective area (m²) | Assembly area × reference efficiency × packing, wiring, mismatch, temperature and life factors |
| Available terminal power (W) | Operating flux × effective area × illuminated fraction × positive center-ray cosine |

Reference irradiance identifies the efficiency measurement. The linear model
uses operating irradiance once. For each life effect the study supplies either
a direct remaining factor or a fractional annual loss compounded over
`array_age_years`. Radiation uses a direct remaining factor paired with the
corresponding `fluence_1mev_e_cm2`. The other categories are `ultraviolet`,
`micrometeoroid`, `thermal_cycling` and `contamination`. Absent categories
have unit factor and are identified in the derivation. A lumped inherent
degradation factor would overlap assembly and temperature terms.

For a numerical check, the AZUR 4×8 bare cell has 30.18 cm² active area,
2.411 V and 0.504 A at its beginning-of-life maximum-power point. These give
1.215 W, or approximately 403 W/m² at 28 °C and 1367 W/m². The relative Pmp
temperature slope is the sum of the relative Vmp and Imp slopes at the
chosen fluence. AZUR gives a Vmp slope of −6.7 mV/°C at beginning of life and −7.2 mV/°C at 10¹⁵ electrons/cm², over 28–140 °C. Select the coefficient at the studied fluence and treat temperatures outside its measurement range as extrapolations. The test also checks the tabulated degraded power at
10¹⁵ equivalent electrons/cm². [AZUR 3G30-Advanced, p. 2](https://www.azurspace.com/media/uploads/file_links/file/bdb_00010891-01-00_tj3g30-advanced_4x8.pdf)
and [NASA Small Spacecraft Technology State of the Art, power](https://www.nasa.gov/smallsat-institute/sst-soa/power-subsystems/).

## Replaceable generation providers

`Resource.Generation` separates power-source calculations from storage dynamics:

- `prepare(asset, context, configuration)` returns one opaque session and a
  JSON-safe assumptions map.
- `boundaries(session)` declares known absolute-epoch discontinuities.
- Optional `search_boundaries(session, source)` returns contact boundaries and
  evidence, unknown, or an error using a checked runtime state source.
- For independent sources, `evaluate(input, session)` returns `{:ok, nonnegative_bus_watts, metrics}`,
  `{:unknown, reason}` or `{:error, reason}`.

For the direct battery bus the built-in solar provider instead returns prepared
string curves for the coupled solve.

Input is the resource model's sampled state, full pointing, mode, scope, phase
and interval timing. Generation is frozen at the midpoint for that resource
interval. The prepared session is reused through candidate and final replays;
midpoint source calls are within the battery-step evaluation budget. Contact
searches have a separate explicit state/function evaluation budget and are
cached per asset, model and horizon. Their complete reports are retained in
resource assumptions; errors abort analysis and incomplete searches make that
model unknown without hiding independent model violations. The initial
zero-duration battery check does not query source power.

`Battery.prepare_with_generation/4` accepts an explicitly trusted `{Module,
configuration}` provider. A custom resource model can delegate to it for other
sources or higher-fidelity array physics. The JSON adapter chooses only built-in
`constant`, `piecewise_constant` and `solar_array` sources; it never loads a
module named by input text. Existing declared-power JSON studies retain their
behavior. Battery sessions are opaque; call `prepare` again for a changed
configuration rather than mutating a prepared session.

## Evidence, numerical sensitivity and limits

Resource samples include nested `generation_evidence`: Sun direction, panel
normals in inertial axes, incidence cosines, nominal unshadowed incident watts,
per-panel bus power, shadow state and shadow margin. Top-level metrics retain
load, generation and battery power. Cadences all gate selection, and the battery
is replayed through the entire declared horizon for every accepted candidate.

Each resource model now reports `state_comparison`, with final-state and minimum-
state ranges across all tested cadences. These are comparisons of top-level
numeric state fields under the same initial conditions. If any cadence lacks a
complete final state, comparison is incomplete; missing numeric fields are not
silently treated as zero. Classification agreement alone does not imply numerical
agreement. No automatic numeric-spread tolerance or finest-grid oracle is added.

The reference adapter also attaches `solar_generation_diagnostics`, available to
programmatic callers through `Resource.SolarDiagnostics.annotate/1`. It records
observed power ranges and shadow-change brackets from actual midpoint epochs.
The Markdown report includes those brackets and energy spreads. Full input and
power traces remain in `report.json`.

Contact discovery uses the same checked state callback as planning replay, with
an explicit maximum scan step, root tolerance and budget. It is not inferred from
stored trajectory cadence. Environment coverage gaps remain unknown, while
provider errors and budget exhaustion fail analysis. Arbitrarily narrow contacts
or grazes may remain undiscovered; zero contacts does not prove continuous
sunlight. Root bounds apply to the supplied numerical model only.

The rated model omits body flattening, atmosphere, terrain, reflected/albedo power,
array self-shadowing, deployment, thermal transients, maximum-power tracking and regulator dynamics. Finite-Sun disk overlap does not provide an
operations acceptance certificate or a conservative energy bound.

## Verification scope

Analytic cases check normal/60°/90°/back-face incidence, mounting transforms,
efficiencies, opposed panels and shadow tangency/near-limb behavior. Seeded cases
compare shadow state against a separately formulated forward ray–sphere
intersection. A circular toy orbit has independently derived point-Sun eclipse
contacts at `pi ± asin(R/r)` and known illuminated duration; the full-horizon
battery test compares its energy against that analytic duration and examines
cadence differences. Other tests verify attitude-dependent candidate rejection,
terminal maneuver/hold power, environment-coverage truncation, opaque source
sessions, malformed assumptions and provider failures. These checks verify the
implementation under declared approximations, not actual solar-array or eclipse
performance.

Historical verification of the initial cylindrical-power slice: all 5,204 fast-suite tests passed (1,142
integration/exhaustive checks excluded); all 131 focused mission-analysis/mission
CLI checks passed. The unknown-input report-rendering regression and solar CLI
checks passed after the renderer refinement. The frozen numerical baseline
command still passes. Formatting and diff whitespace checks pass; independent
review found no remaining blocker. Full integration/exhaustive suites were not
rerun. The new solar tests use analytic and alternate geometric formulations;
the existing frozen Orekit baseline does not validate solar hardware or the new
power model against an independent flight/array simulator.


The finite-Sun consumer migration passed all 5,241 fast tests (1,143 excluded),
41 focused capability/schema/validation/solar-array checks, both solar CLI
integration tests, and the frozen numerical mission baseline. New cases cover
partial/total lighting, contact brackets on an analytic runtime source, source
and environment gaps, budget failure, error propagation and independent resource
violations. Independent review found no remaining blocker. Full integration and
exhaustive suites were not run; see [event migration evidence](orbital_events.md#consumer-migration-evidence).


[Independent finite-Sun checks](event_verification.md#independent-finite-sun-reference)
now compare catalog contacts, visible fractions and the actual solar-array
consumer with frozen Orekit angular geometry and independently integrated disk
areas. These are matched-model geometry and power checks; they do not validate
array hardware, the radiance approximation or integrated battery-energy error.

## Power conditioning and storage limits

Panel efficiency is referenced to the declared assembly area. When only a cell
efficiency is available, account for active cell coverage before binding it.
An optional `max_array_input_w` clips the sum of the illuminated panels'
terminal watts before bus conversion. With this rating, per-panel evidence
reports `array_terminal_w`, and the total reports the available array power,
`array_clipped_w` and delivered `bus_w`.

Battery configuration accepts `max_charge_bus_w` and `max_discharge_bus_w`.
An omitted rating leaves that transfer unconstrained, zero prohibits it, and
JSON null makes the model result unknown. Charge surplus beyond the bus rating
or storage capacity accumulates as curtailed Wh. Demand above the discharge
rating produces a power check in W. Rate and stored-energy shortages both
contribute to unserved Wh. Array clipping occurs upstream of battery curtailment.

The conditioned spacecraft example composes a pinned regulator and balanced
identical packs. Cell and regulator efficiencies multiply. Installed terminal
charge watts divided by charge-regulator efficiency give the bus charge
ceiling. Installed terminal discharge watts times discharge-regulator
efficiency give the bus discharge ceiling. The rated model assumes the panels and
packs can operate at their specified electrical conditions. For the rated variant, voltage matching,
converter operating-point tracking and individual channel limits require
separate hardware analysis.
