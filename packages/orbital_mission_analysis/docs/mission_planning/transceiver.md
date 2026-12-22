# Planning RF terminal service

The [transceiver](../../../orbital_transceiver/README.md) uses the same
surface-site, opportunity, attitude and resource interfaces as the
[frame imager](imaging.md). Each request books one continuous interval
for one ground terminal. The spacecraft either receives or transmits.
The service budget counts seconds. The recorder counts information bits.

## Reproduce the example

From `packages/orbital_mission_reference` run

```sh
MIX_ENV=prod mix run ../orbital_bench/dev/benchmark_transceiver.exs
```

For platform trajectory preparation and native solar contacts append
`--platform-nif PATH --prepare-nif PATH` with the extensionless libraries
from the [fleet guide](refined_fleet_scaling.md). Run each configuration
in a fresh VM. The payload and combined recorder and battery replay use
scalar callbacks. No reflector library is needed for these kernels.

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

## Geometry and budget

The bus points the payload reference axis at geocentric nadir, with roll
set by the study. A two-axis antenna steers toward the terminal through
at most `steering_limit_deg` (L). Set L to zero for a fixed nadir mount.
For off-nadir angle η the residual look angle is θ = max(0, η − L).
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

| Stage | Wall time |
|---|---:|
| Opportunity generation | 32.01 s |
| Endpoint verification | 0.058 s |
| Scheduling, including final resource replay | 77.26 s |
| Final resource replay alone | 10.77 s |
| Total planner call | 110.52 s |

This single run used native trajectory preparation and solar contacts for
all 16 spacecraft. Input construction and reconstruction of the screening
counts are outside the timed call. The fleet report counted 24,236,375
opportunity evaluations and 4,843,308 resource evaluations.
