# Planning RF terminal service

The [transceiver](../../../orbital_transceiver/README.md) uses the same
surface-site, opportunity, attitude and resource interfaces as the
[frame imager](imaging.md). A contact plan allocates sessions across
visible spacecraft and ground terminals. A demand specifies seconds or
information bits per period, or a [capture delivery deadline](imaging.md#joint-planning).

## Reproduce the example

From `packages/orbital_mission_reference` run

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_transceiver.exs
```

For platform trajectory preparation and native solar contacts append
`--platform-nif PATH --prepare-nif PATH` with the extensionless libraries
from the [fleet guide](refined_fleet_scaling.md). Run each configuration
in a fresh VM. The recorder uses scalar callbacks. Eligible compact solar battery
checks can use the platform kernel on the same interval grid. No reflector library is needed for these kernels.

To inspect the inputs and full planning result in IEx, use

```elixir
alias Orbital.MissionReference.{Attitude.Reference, TransceiverStudy}
{mission, study} = TransceiverStudy.inputs!(1, 12)
report = Reference.run!(mission, study, TransceiverStudy.options(mission))
report["attitude_planning"]["resource_feasibility"]["assets"]["demo-1"]
```

The default study uses 16 mixed-design spacecraft, 256 unique sites and
24 hours. Half the terminals send and half receive. Each booking lasts
20 seconds at 250,000 information bit/s. Each spacecraft starts with
700 Mbit in a 2 Gbit recorder and has a five-minute playback allocation
at the end of the day. Initial inventory covers even 128 transmissions
before that allocation. The planner checks a Sun-axis rule every five
seconds and integrates resources at ten-second cadence with splits at
phase and contact boundaries. Sampling does not certify the intervals
between checks.

The [catalog](../../../orbital_mission_reference/priv/transceiver/catalog/documents/spec.md)
describes a synthetic dual-band antenna and radio. The
[design](../../../orbital_mission_reference/priv/transceiver/design.json)
pins the bindings by digest. Only its radio is installed on the example
bus, whose mass assumptions are unchanged. The
[terminal file](../../../orbital_mission_reference/priv/transceiver/terminal.json)
supplies a synthetic modem threshold, channel losses and terminal ratings.
These are engineering assumptions without a spectrum authorization or
an availability prediction.

## Allocating continuous and pass-based links

A study's `contact_plan` groups requests into demands. A request describes
one terminal and one transmission clock. A demand can name several requests
and eligible spacecraft. Use one demand per spacecraft for independent
downlink targets, or list several spacecraft if any one can provide service.
Every request must belong to exactly one demand. Members agree on bounds,
minimum duration, priority (`value`), direction and storage policy. Requests
for the same terminal use the same site coordinates, height and mask.

For example, this study fragment asks for 45 Mbit per half day from one
spacecraft. The two members can be different terminals or different clocks
at the same terminal. Their RF parameters remain on the mission requests.

```json
{
  "contact_plan": {
    "sample_step_s": 5,
    "retry_step_s": 300,
    "max_retries": 3,
    "assets": {"vehicle": {"links": 1, "handover_s": 15}},
    "terminals": {"gateway": {"antennas": 2, "setup_s": 10, "teardown_s": 20}},
    "demands": {
      "playback": {
        "members": ["slow", "fast"], "assets": ["vehicle"],
        "starts_at_s": 820497600, "ends_at_s": 820584000,
        "direction": "transmit", "from_storage": true, "priority": 3,
        "kind": "volume_bit", "amount": 45000000, "period_s": 43200,
        "min_session_s": 20, "max_session_s": 300,
        "min_gap_s": 30, "max_gap_s": 21600
      }
    }
  }
}
```

Use `link_s` for a service-time quota. Periods begin at the demand start,
and a partial final period receives a proportional target. Supply a nominal
orbital period in integer seconds if appropriate. The engine does not infer
one from an orbit. A session stays in one period, and surplus never carries
over. A continuous link split at a period boundary pays setup and teardown
for each reservation. The minimum session and whole-second rounding can deliver more than
the quota. The maximum gap is optional. It applies to the entire demand,
including the leading and trailing gaps and gaps across period boundaries.
A violation makes `met` false even if all volume targets were reached.

The planner visits feasible starts in chronological order on a one-second
grid. At a tie it prefers higher priority, then quota over extra cadence
service, fewer available spacecraft–terminal pairs in the current period,
earlier expiry and stable identifiers. It counts each pair once across
clocks. Within a demand it selects the fastest available operating point
with sufficient dwell. Each session uses constant coding and modulation.
A clock change requires another reservation. Frame-by-frame adaptive
coding and modulation is outside the model.

Each terminal has identical antenna lanes. A session occupies one lane
over the half-open interval from setup start through teardown, excluding
the teardown endpoint. The entire reservation fits within the horizon.
Each spacecraft and each demand can serve only one session at once.
Changing stations requires the asset's handover gap in addition to satisfying
the usual motion constraints. Each reservation pays the terminal overhead,
including when successive sessions use the same clock.

A session ends when the quota is filled or the first applicable limit
is reached. Limits include visibility, maximum session duration, period
end and a higher-priority arrival that would lose the last free lane.
For the latter, the cut precedes the arrival by setup plus teardown.
This lookahead is local to a terminal. A session at a different terminal
can still occupy the preferred spacecraft. Before committing, the planner
checks the link at both endpoints, the RF cadence and the minimum-duration
endpoint. A failed sample shortens the proposal to the last feasible sample.
If that leaves too little time, the next attempt must start past the dip.
A physical refusal gets a minimum-length trial if the proposal was longer.

After refusal at a start, the planner advances by at least `retry_step_s`
(positive integer seconds). Each window gets at most `max_retries` additional
attempts per period. Zero disables retries. The ledger's `attempts` records
refused starts and actual retries. This bounded search can miss feasible
starts between retries. A successful booking leaves its remainder available. Extra minimum sessions can maintain cadence near the gap
deadline. This heuristic offers no guarantee of optimality.

A contact plan requires an attitude horizon. It can share that horizon with
frame imaging through `contact_plan.captures`. Summed illumination and
command delivery are excluded. A storage-backed transmission needs an
activity mode and a recorder. In an RF-only plan, inventory comes from
initial fill, idle production and earlier receive sessions. External recorder
contacts remain fixed inputs. The separate campaign contact allocation
report still uses its own contention clusters.

## Inspecting and verifying a shared gateway

From `packages/orbital_bench` run `MIX_ENV=prod mix run dev/benchmark_contact_study.exs`.
The example uses the local ephemeris excerpt. To inspect the mixed day in
IEx from the same directory, run

```elixir
alias Orbital.MissionReference.{Attitude.Reference, ContactReplay, ContactStudy,
  PlanRevision.Snapshot, TransceiverStudy}
alias Orbital.MissionVerification.PlanValidation.Checker
spk = File.read!("../orbital_astro/test/fixtures/ephemeris/de440s-excerpt.bsp")
{mission, study} = ContactStudy.inputs!(spk, :mixed)
opts = Keyword.delete(TransceiverStudy.options(mission), :verification_sink)
report = Reference.run!(mission, study, opts)
:ok = ContactReplay.verify!(mission, study, report)
inputs = %{"mission" => mission, "study" => study, "service_unavailable_asset_ids" => []}
Checker.snapshot(Snapshot.new!(inputs, report))["status"]
report["contact_allocation"]
```

`ContactReplay` regenerates inertial positions and Earth rotations from the
study inputs. The independent checker uses those saved samples and the
declared site and hardware to recompute elevation, pointing and link
margin. It checks both endpoints and the declared cadence. A dip between
samples can go undetected. Full snapshots retain resource samples for
independent battery and FIFO accounting. Use the separate
`PlanValidation.Contacts.verify/2` audit for compact reports. Contact
snapshots cannot be revised as single-request commitments.

In `contact_allocation`, each session names its activity, demand, member,
asset, terminal and lane. The session also records the sample trace, minimum
margin, rate, volume and scarcity count. Demand rows list periods, gaps and
unmet amounts in the requested units. Asset and terminal totals distinguish
offered information bits (`volume_bit`) from required recorder reads
(`playback_bit`). Only uniquely owned demands contribute to an owner's
unmet amounts. Shared demands appear by ID. Terminal busy time includes
overhead, and utilisation divides by the horizon times the antenna count.

In the numerical Sun/Moon example four GEO vehicles at two longitudes
share two lanes. The six sessions deliver 26.505 Gbit and occupy 111,440
antenna-seconds including overhead, or 64.49% of the two-lane day. One
vehicle uses 250 kbit/s in the first half and 200 kbit/s in the second
when the faster clock loses margin. Another vehicle adds 20 seconds of
service at the 32,000-second gap deadline. Attitude profiles use 60-second
spacing, path checks use 30 seconds and RF samples use five seconds.

In the mixed case a GEO
session stops at second 688, freeing the lane after 20 seconds of teardown
and 10 seconds of setup for a LEO pass at second 718. The GEO vehicle
resumes at second 808. In the saturated case a 630-second usable window
fits two 300-second sessions with one 30-second turnaround, leaving
150 Mbit of the requested 300 Mbit unmet.

On an M1 Pro the full reference runs took the following wall times in
seconds. Scheduling includes physical trials. Snapshot verification includes
the RF audit. Source replay regenerates the sampled states separately.

| Study | Discovery | Scheduling | Physical trials | Source replay | RF audit | Snapshot |
|---|---:|---:|---:|---:|---:|---:|
| GEO | 2.364 | 3.878 | 2.981 | 0.535 | 0.109 | 0.606 |
| Mixed | 1.923 | 1.344 | 1.020 | 0.322 | 0.0013 | 0.287 |
| Saturated | 0.605 | 1.093 | 0.458 | 0.123 | 0.0003 | 0.267 |

For one GEO vehicle and one gateway, going from one to four independent
clocks increased discovery from 0.520 to 1.413 seconds and from 63,375
to 253,500 evaluations. The script runs the clock counts in both orders.

## Geometry and budget

The bus points the payload reference axis at geocentric nadir, with roll
set by the study. A two-axis antenna steers toward the terminal through
at most `steering_limit_deg` (L). Set L to zero for a fixed antenna.
Hardware may supply `antenna_boresight_body`, a nonzero three-vector. Its
default is the payload +Z axis mapped back through the mount. The profile
rotates the antenna axis into the inertial frame. For its angle η to the
station the residual is θ = max(0, η − L). Co-aligned hardware on a nadir
bus recovers the off-nadir formula. Discovery assumes nominal pointing.
Physical admission and credited sessions use the achieved boresight.
It must be at most `maximum_residual_look_angle_deg`. The reciprocal
cosine pattern uses full half-power beamwidth in degrees and absolute
peak and floor gains in dBi. The model assumes instantaneous mechanical
steering. It omits scan loss and gimbal rate limits.

Elevation must meet both the request and site masks. Nonnegative elevation
puts the line of sight in the outward half-space of the local geodetic
tangent plane. The model assumes a clear local horizon at the declared
ellipsoidal site height and omits terrain, horizon dip and refraction.

For each direction provide the spacecraft carrier and allocated bandwidth
in Hz. The request's [Transmission declaration](../../../orbital_link/README.md#select-a-symbol-rate)
contains exactly one symbol clock. Its occupied bandwidth must fit the
allocation. The threshold, implementation and modulation losses and
`required_margin_db` determine the required C/N₀ for that clock.

| Direction | Peak EIRP (dBW) | Peak G/T (dB/K) |
|---|---|---|
| Receive | Terminal input | Spacecraft peak gain − 10 log₁₀(system temperature in K) |
| Transmit | 10 log₁₀(RF power in W) − feeder loss + spacecraft peak gain | Terminal input |

Refer receive system temperature to the same antenna port as peak gain.
Include feeder loss and receiver noise in that temperature. On transmit,
specify RF power at the amplifier output before the feeder.

C/N₀ in dB-Hz is the sum of peak EIRP and peak G/T minus free-space,
spacecraft pointing, terminal pointing, polarization and atmospheric losses,
minus 10 log₁₀(k). Boltzmann's constant k is 1.380649 × 10⁻²³ J/K.
Free-space loss is 20 log₁₀(4πρf/c) for range ρ in metres. See the
[ITU handbook on P.525](https://www.itu.int/dms_pub/itu-r/opb/hdb/R-HDB-54-2009-OAS-PDF-E.pdf#page=14)
and the [NASA ACTS link-budget appendix](https://ntrs.nasa.gov/api/citations/19890010985/downloads/19890010985.pdf#page=84).
The reported link margin subtracts the required C/N₀, including the
policy margin, exactly once. Zero remaining margin passes.

Polarization ratios are signed minor-to-major electric field amplitudes
in the same propagation convention, positive for right hand and zero for
linear. The budget uses the worst coupling over all relative tilts.
Zero coupling fails the polarization check and leaves C/N₀ and margin
null. Terminal pointing loss is a constant allowance in dB.

Supply `attenuation_db` as 2–181 pairs of elevation in degrees and total
excess attenuation in dB, including rain. Elevations strictly increase
from the mask or lower to 90°. Losses are nonnegative and non-increasing.
Omission or an all-zero table assumes zero attenuation. Below the first
node the reported loss stays at its first value and the mask fails.
Linear interpolation bounds a physical curve from above only where it is
convex between nodes, as for a cosecant law. Otherwise the caller must
supply conservative allowances. Include sky noise in the fixed receiver
temperature or terminal G/T. There is no interference, Doppler, adaptive
rate, multi-beam scheduling or atmospheric noise calculation.

## Screening and verification

Preparation folds the link constants into peak C/N₀ at 1 km. The largest
possible range in km is 10 raised to (peak C/N₀ − required C/N₀ − minimum
table loss) / 20. The range lower bound for a position ball of radius d
is its centre's distance to the terminal minus d, clamped to zero.
The screen also bounds elevation and, for L plus the residual limit below
90°, off-nadir angle. Unknown enclosures pass through. A polarization
null rules out every range. Surviving spans still require scalar checks.

The [independent fixture](../../../orbital_transceiver/test/fixtures/budget.py)
uses linear power transfer and complex Jones vectors for 21 elevations
in each direction at 600 km altitude. Tests compare C/N₀ and margin within
10⁻⁹ dB and check a matching transmit case against the pass-capacity radio.

## Mode loads and delivery

Configure battery and recorder models for dynamic checks. Without those
models a link opportunity alone says nothing about available energy or
stored bits. Idle power is present in every mode. During service the
active DC rating replaces idle power. With `payload_power_as_heat` the
thermal node receives the full DC load without radiated-power credit.
A static request cost can charge transmitter-on seconds against a duty budget.

Receive writes net information bits. Transmit with `from_storage` false
models service only. With it true, [required playback](attitude_planning.md#payload-loads)
must supply the full rate. Playback draws from a common inventory. The
model makes no promise about which product reaches a particular terminal.

## Measured fleet day

On an Apple M1 Pro with four workers and both platform libraries loaded,
the planner booked all 128 receives and 128 transmissions. Planning, path
and resource checks passed. The fleet started with 11.2 Gbit, recorded
640 Mbit, delivered 640 Mbit to terminals and downlinked 11.2 Gbit during
allocated playback. Final inventory, loss and pre-empted capacity were
all zero. The [overlap test](../../../orbital_bench/test/data_budget_test.exs)
exercises pre-emption and checks the two playback totals independently.

The horizon index excluded 111 of 4,096 spacecraft–terminal pairs. The
combined radio bounds excluded another 770, leaving 3,215 for search.
Of 621,428 horizon-visible 30-second blocks, 92,873 survived the first
radio screen. Finer bounds run before scalar opportunity search.

| Stage | Mean wall time for two runs |
|---|---:|
| Opportunity generation | 31.18 s |
| Endpoint verification | 0.054 s |
| Scheduling including resource replay | 54.06 s |
| Final resource replay alone | 1.94 s |
| Total planner call | 85.66 s |

Both runs used native trajectory preparation and finite-Sun contacts.
Input construction and reconstruction of screening counts are outside
the timed call. Each report counted 24,236,375 opportunity evaluations
and 4,803,844 resource evaluations. The two reports matched exactly.
The native battery fold shares the recorder's mandatory interval edges.
Keeping both models scalar took 128.23 s in a separate run with the
same report. The former planner took 106.31 s with scalar resource
callbacks, overlapping 23.12 s of route selection with discovery.
Chronological selection waits for all spacecraft. It screened 296 arcs
and refused 40 starts, compared with 266 arcs and 10 refused starts.
No retry was needed before another candidate served each demand.
The independent RF audit over the compact report took a median of
24 ms after warmup and is outside the timed call.

The former study committed routes in spacecraft order. Chronological
selection changed the serving spacecraft for 195 requests. Of the 61
that stayed on the same spacecraft, 58 moved up to the next integer
second and three used another slot. Three old placements conflicted
with a lower-priority booking at another station under the new schedule
when allowing for the two-second handover. All quotas were still met.
The FIFO totals were unchanged. Earlier receives waited longer for the
fixed end-of-day playback, increasing mean known-bit latency from
65,237 to 79,936 seconds. The objective does not minimise latency.

A proposed contact samples its own RF law on the closed service interval,
including both endpoints. Setup and teardown reserve the lane and earn no
service. The activity uses the same law and mount for acquisition and tracking.
