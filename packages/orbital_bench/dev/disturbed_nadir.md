# Stored momentum and disturbances on moving nadir

## Registration before scoring

Repeat the [full-force experiment](field_nadir.md) in host simulation. Keep
the supplied ReferenceStandIn, grant, independent navigation screens and
shadow-only authority. Truth enters synthesis and independent scoring only.
Keep P0 and its recordings unchanged. NDR v3 binds a diagonal plant and
an integer external torque ceiling in µN m. No fault schedule enters replay.

### Synthetic vehicle and loads

Use exact locked principal moments (4,5,6) kg m² in plant and controller,
axial X,Y,Z,Z wheels with 0.02 N m and 0.2 N m s limits. Start at rest
with the selected inertial momentum along the measured prior orbit normal
or radial, rotated into the initial body and split equally on Z. Add
independent uniform ±0.0001 N m s errors per wheel (seed + 20000).
Retain the paired attitude and receiver streams. All vehicle parameters,
dipoles and multiples are stress choices. No hardware distribution is implied.

Use [NASA TM-20210017131](https://ntrs.nasa.gov/citations/20210017131)
and the design equations in SP-8024, SP-8058, SP-8018 and SP-8027.
See also Wertz, Spacecraft Attitude Determination and Control §17.2
and Markley & Crassidis, Fundamentals of Spacecraft Attitude Determination
and Control for the rigid body and momentum bias conventions.

* At every RK4 stage use 3μ/r³ n × Jn with n the body radial unit
  vector. The half inertia spread bounds |n × Jn| by 1. At r ≥ 6750 km
  this costs <4 µN m. Check against six symmetric point masses.
* Interpolate inertial position, corotating relative velocity, terrestrial
  dipole and illuminated pressure direction from adjacent seconds of the
  full-force inputs (rotation rows 0–2 and radiation acceleration row 10).
  Freeze density at the [ECSS-E-ST-10-04C Table G-4](https://ecss.nl/wp-content/uploads/standards/ecss-e/ECSS-E-ST-10-04C15November2008.pdf)
  row below the minimum altitude, padding D by one row. Drag opposes flow
  velocity relative to the air with magnitude ρv² C_D A/2, v ≤ 8300 m/s,
  C_D = 2.2 and A = 0.25 m². Apply both forces at +0.025 m on body Z.
* Use [IGRF-14](https://www.ngdc.noaa.gov/IAGA/vmod/coeffs/igrf14coeffs.txt)
  degree one only. Rotate m = (−1410.3,4545.5,−29350) nT from terrestrial
  axes and use (6371.2/r)³(3n(n·m)−m), bounded by 51 µT. Cross a
  body X dipole of 0.1 or 0.5 A m² with this field.
* Use 4.7 µPa (1361 W/m² divided by light speed and 0.983², rounded up),
  reflectivity factor 2, giving ≤0.06 µN m. B and C are dark throughout.

| Arc | km row | Moderate / high long-term density (10⁻¹² kg/m³) | Sum caps (µN m) |
|---|---:|---:|---:|
| A | 380 | 5.95 / 14.4 | 12 / 37 |
| B | 540 | .477 / 1.91 | 10 / 31 |
| C | 780 | .0226 / .159 | 10 / 30 |
| D | 440 | 2.18 / 6.40 | 11 / 33 |

### Evidence available at assessment

Keep the existing domain, freshness, clearance and numerical screens.
Let M = 180e6/π, T the declared torque cap in SI, h the estimated
inertial total momentum at assessment. The body error is at most
√6·10⁻⁴ + 6√3·10⁻⁷. Allow .00025 including rotation at 50 µdeg
for |h| ≤ .25. True inertial momentum moves by at most 10T in ten
seconds, so both future true and measured momenta lie within
L = .0005 + 10T of h (the rotation allowance still fits up to .26).
Set H = |h| + L. For the current inertial reference rate r set

    G = (M |r × h| + 110 |h| + .0014 M L) / 2
    b = .0014 + H/2
    A = ceil((.01(X+50) + .16·11 + .002(V+11) + 24
              + M T/4 + G + 11 H/2 + b V) / (1−b))
    X ← X + V + ceil(A/2)
    V ← V + A

Start with measured error plus 50 and measured relative speed plus 12
as in [moving nadir](moving_nadir.md). Use the last A for all ten holds.
Refuse if V + 80215 + 11 reaches 114590 or a domain check fails.
The 24 pays two reference acceleration caps, rate reset and rounding.
The 110 includes ten flow and reset increments. For either gyro term
split ω into transported reference and relative rate. Each cross product
costs at most 2G + (V+A+11)H in microdegree units before division
by minimum inertia 4. Charge both, allowing complete feedforward loss.
Continuous transport adds .0014(V+A), giving the denominator above.
For any partial hold s, the integrated diagonal wheel gains B satisfy
0 ≤ B ≤ sI even after stops. They commute with J and the two Z gains
average. Thus |(I−.16B)δ₀| ≤ |δ₀| for initial relative rate δ₀.
Only damping knowledge error contributes to speed growth. This is a
speed bound, not a bound on instantaneous acceleration. Check it with
random independent piecewise gains and stops at ≥64 steps per hold
and an adversarial disturbance at the cap.

### Cells and verdict

Use white (5 m,.05 m/s), seeds 8000000–8000255 per arc. Include a
correlated B representative. P0 repeats the old plant. P1 has new J
alone, P2 moderate and P3 upper loads. P4 adds .02 and .08 N m s
normal bias to P3. P5 adds radial 0/.001/.005/.01/.02/.04/.08 to P2.
P6 scales all P2 torques and the cap by 1/3/10/30 (four separate levels).
Reuse P2 for both controls. Require the two-sided 95% Wilson lower
endpoint ≥.95 on all 256 attempts per block. No permissive decisions,
unresolved intervals or containment failures on executes. Go requires
P1–P4 on every arc plus coverage, physics, replay and budgets. Otherwise
report conditional passes and the limiting tested levels. Empty fails.

Use the first 64 seeds per arc for each challenge. From 360 s lose each
wheel separately, all four or half of all four torques on high P4 and
the largest passing P5 per arc. Any execute outside E fails the bound.
Repeat on moderate .08 normal bias if high P4 never executes. On moderate
.02 normal bias reverse torque polarity or force either rated sign on
X,Y,first Z from 330/359/362 s. Apply +X body impulses of 1e−5, 1e−4,
1e−3 N m s at 355.5 or 365.5 s, or seize Y at 365.5 s transferring its
momentum to the body. Continue scoring through 370 even after refusal.
At each current packet independently check the primary residual against
2δ + 1e−15. Latch zero command and unknown evidence immediately.
Achieved minus published impulse above 4δ + 2e−15 guarantees detection
on consecutive packets. Require zero executes when guaranteed by 360.
Report missed reversals, impulses, detection times and excursions beyond
the declared model separately. Any permissive execute excludes that
fault class. No post-decision protection claim.

Enclose relative angle and speed and absolute pointing (<50000 µdeg)
using independent reference flow and achieved torque, momentum and load
bounds, subdividing ambiguous intervals to depth 12. Verify physical
clearance, knowledge, grant margins, wheel headroom and stops. Require
per-hold impulse closure within 1e−14 N m s, quaternion norm within
1e−12, inertial momentum balance within 1e−7 N m s by independent
endpoint quadrature, six-mass torque within 1e−12 N m. Double the eight
substeps on representatives, preserving decisions within 1e−7 rad
attitude and 1e−8 SI rate and wheel differences. Require exact standalone,
local and two-worker replay, Linux x86-64 bytes and ≤20 KB new goldens.
Use the field study cross-build tolerances and exact discrete results.

Seven alternating warmed release medians on the same host. Allow +5 ns/tick
for unchanged G against alternating prior binaries (informational if
unavailable), +25 ns/tick for new G against current G. Preflight ≤5 µs,
assessment median ≤20 µs, report tails and counters. Zero walk allocations,
512/2048 B input/output rows, linked application stack ≤7680 B including
playback. Report plant costs with and without loads and grid timing.

## Results and decision

**No-go for the full envelope.** Under moderate loads the diagonal
plant passed on all four arcs through 0.005 N m s initial transverse
momentum. All upper-load blocks deferred, even with no initial bias.
Retain the earlier recordings and supplied attitude. No operational,
hardware, estimator or fault protection claim follows.

### Availability and physical checks

Entries are executes out of 256 attempts per arc. Each 256/256 block
has Wilson lower endpoint .985216. The 184/256 block gives .660753.
The minimum passing intersection refers only to tested grid points.

| Vehicle and load | A | B | C | D |
|---|---:|---:|---:|---:|
| P0 control, P1 diagonal, P2 moderate, each | 256 | 256 | 256 | 256 |
| P3 upper, P4 upper with either normal bias, each | 0 | 0 | 0 | 0 |
| P5 moderate with .001 or .005 radial, each | 256 | 256 | 256 | 256 |
| P5 .01 radial | 0 | 184 | 256 | 0 |
| P5 .02, .04 or .08 radial, each | 0 | 0 | 0 | 0 |
| P6 moderate times 3, 10 or 30, each | 0 | 0 | 0 | 0 |

The unscaled moderate profiles passed at declared caps of 10–12 µN m.
All tested upper and multiplied profiles at 30 µN m or more failed
availability. The interval (12,30) was untested. These are paired
vehicle and environment choices, not a universal torque threshold.
The 0.5 A m² residual dipole assumption dominates the upper budget,
contributing 25.5 µN m of the declared 30–37 µN m on every arc.
Characterize this dipole before extrapolating to another vehicle.

Component ceilings in µN m follow, with moderate / upper pairs.
Drag is rounded up to .001 µN m and the total to whole µN m.

| Arc | Gravity gradient | Drag | Magnetic | Radiation | Declared |
|---|---:|---:|---:|---:|---:|
| A | 4 | 2.819 / 6.821 | 5.1 / 25.5 | .060 | 12 / 37 |
| B | 4 | .226 / .905 | 5.1 / 25.5 | .060 | 10 / 31 |
| C | 4 | .011 / .076 | 5.1 / 25.5 | .060 | 10 / 30 |
| D | 4 | 1.033 / 3.032 | 5.1 / 25.5 | .060 | 11 / 33 |

The declared load matters even when the realized load is smaller. For
example on A the upper cap alone costs 530 µdeg/s² rounded up before
transport, feedback, initial errors and growth over ten seconds.
The largest sampled upper load was 18.113 µN m rounded up. A refusal
does not establish that physical tracking was impossible.

Across the 4,352 histories in the fully passing new blocks the smallest
torque and momentum margins exceeded .011847 N m and .117713 N m s.
No clipping or stops. Sampled relative error stayed below 5,347 µdeg
and the continuous absolute bound below 5,552 µdeg. The independent
calculation used inertial rates, principal angles and 24 iterations
of the implicit growth inequality. It agreed on the evidence and
refusals. All nominal executes, including those in the partially
available block, passed continuous angle, speed, clearance and absolute
checks. At each subinterval solve for a speed ceiling with

    |ω̇| ≤ (|τ| + T + |H|max |ω₀|) / (4 − Δt |H|max)

using the triangle bound on achieved wheel torque through stops.
Compare the two linear speed bounds at both ends, then integrate
from the left angle. For absolute pointing restart each second with
the independent truth frame and carry speed and angle through every
substep, including impulses. The 10 µdeg/s² truth allowance retains
the [field study's empirical qualification](field_nadir.md).
Across all cells the largest momentum balance residual was below
4.08e−9 N m s. All eight representatives preserved the assessed
outcome and first alarm at double resolution.

### Post-registration diagnostic on normal bias

Repeat the moderate cases with .02 and .08 N m s along the prior orbit
normal, keeping the same 256 seeds per arc. All eight blocks executed
256/256, each with 95% Wilson lower endpoint .985216. No clips, stops,
permissive differences or unresolved intervals. Absolute pointing
stayed below 6,149 µdeg. Torque and momentum margins exceeded .011775
N m and .037831 N m s. At the same .08 magnitude every radial case
deferred. Momentum nearly parallel to the reference spin contributes
little to the cross product, although it still consumes wheel capacity.
These additional 2,048 histories leave the registered verdict unchanged.

### Fault limits

All six covered gain histories passed on the largest admitted radial
level and the moderate .08 normal bias, 3,072 executes with zero
unresolved intervals or permissive differences. Peak absolute bound
was below 9,211 µdeg. The corresponding 1,536 upper .08 normal
challenges all deferred. The first residual alarm suppresses subsequent
commands, so those histories test loss followed by suppression. Among
the 3,072 executes only ten alarmed, five with X loss and five with
all wheels lost. None of the 512 half-gain executes alarmed. A small
command can lose half its impulse inside the residual tolerance.

The portable test also runs without a monitor. It applies sustained
half gain, zero gain and random gains with individual stops, a moving
reference at .0011–.00139 rad/s and ±10 µdeg/s², initial pose error,
transverse momentum and perturbed pose, rate and wheel knowledge.
It checks angle and speed at every 1/128 s against the ten-second
evidence with the full 37 µN m load directed along relative rate.
A separate .08 transverse case exceeds the continuation screen.

* All 3,072 pre-decision rated runaways exceeded the guaranteed
  threshold. The next packet latched refusal at 331 or 360 s, before
  control and assessment. None executed. After a 362 s onset all
  1,536 latched at 363 s. Continued motor torque defeated suppression.
  Every run exceeded both E and absolute pointing, reaching 9.168°
  sampled relative error rounded up. Each first crossing left a
  depth-limited interval, followed by a witnessed violation.
* For polarity reversal from 330, 359 and 362 s respectively, 188,
  768 and 768 of 768 executed. Only 536, 29 and 6 alarmed by 370 s.
  All executes stayed inside E in this sample. A quiet command can
  reverse below the threshold. Even 30 s lead did not guarantee refusal.
* Body impulses never alarmed. At 355.5 s the two smaller sizes
  executed in every run and .001 N m s always deferred. At 365.5 s
  the two smaller sizes remained contained. All 256 largest impulses
  violated E despite absolute bounds below 49,397 µdeg. The tested
  common contained limit was .0001 N m s. Every Y seizure latched
  at 366 s and violated both limits, with sampled relative error up
  to .829° rounded up. These fault classes remain outside coverage.

Require independent drive indications and a measured response-time
bound before relying on protection. Check zero-speed friction, inertia
uncertainty, unloading and real load histories before extending the
vehicle model. A fresh study could test a directional load bound and
separate momentum alignment from environmental forcing.

### Replay and performance

Eight input/output digest pairs take 1,064 B. NDR v3 replaces the v2
version byte with 3, then inserts a little-endian u16 load ceiling
(0–360 inclusive) immediately after the seven-byte field prefix.
The version fixes J, wheel precision and the actuator latch.
Recordings 30–32 use correlated B with moderate .02 normal bias,
upper .08 normal bias and moderate .02 with a positive X runaway
at 359 s respectively. Recording 33 uses A at 30 times moderate.
Recordings 34–37 use the largest passing white radial level on A–D.
All use seed 8000000. Earlier recordings retain their original format.
Standalone, local and both loopback workers agreed. File and Port
playback also agreed with network and fixture reads denied. Linux
x86-64 Rust 1.100 reproduced the representative bytes and summaries
from the identical force inputs.

On an arm64 M1 Pro with Rust 1.101, the first shared layout added
18.08 ns/tick to G in paired medians. The revised walk passes the
generated reference directly, keeps indications local, assembles the
full tick only at assessment and borrows playback outputs. Across
seven alternating pre-change and final binary pairs the median
difference was
−7.19 ns/tick (range −17.18 to −6.07). The median unchanged G walk
was 374.89 ns/tick before and 367.70 after. In the final common
executable the paired G and disturbed medians were 374.77 and
375.22 ns/tick respectively
(median paired difference +.45). Fixed playback measured 118–121 ns
against about 126 initially. The new preflight took 2.667–2.709 µs,
assessment medians 7.875–8 µs. One of 896 exceeded 20 µs at 24.042 µs
with 9/19 µs user/system including counters, no faults or switches.
No deadline claim.

No walk allocations. State 6,640 B, inclusive 10,560 B with the
unchanged 5,016 B immutable field counted separately. Input/output
rows 309/931 B at most. Borrowing results and separating the filter
update from forecast and control reduced the initial verified path
from 8,288 to 6,304 B. Linked application stack including playback
was 4,768 B fixed, 6,672 B J₂ and 6,352 B for both G profiles.
Cold field construction and host replay frames were 8,256 and
24,256 B. Keep decoding and initialization off constrained stacks.
Plant-only medians for eight steps were 437 ns/s unloaded and
1,393 ns/s with the moderate A environment. The grid and representative
checks took 27.509 s. Median block cost was .964 ms per scored history.
Including the later normal-bias diagnostic took 29.462 s.

### Reproduction

Prepare the [force study](../../orbital_estimation/docs/force_fidelity.md)
directory including full and terms rows. Set F to that directory.
Use the same prepared bytes for cross-build comparison. The optional
fourth argument `records` regenerates the representatives alone.

```sh
export DISTURBED_RECORDINGS="$(mktemp -d)"
bench=packages/orbital_bench/dev
cargo build --release --locked --offline -p orbital_bench_observation
bin=target/release/observation_record
"$bin" nadir "$DISTURBED_RECORDINGS"
time "$bin" disturbed "$F" "$DISTURBED_RECORDINGS"
python3 "$bench/field_stack.py" target/release/orbital_bench_observation
python3 "$bench/field_stack.py" target/release/orbital_bench_observation matched
NADIR_INPUT="$DISTURBED_RECORDINGS/nadir-0.in" cargo test --release --locked --offline -p orbital_bench_observation --features recording-latency --test nadir_cost
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```

Rows give arc index, block, bias, fault, Wilson lower endpoint and
statistics. Loss indices 0–3 remove a single wheel, 4 removes all,
5 halves all. For the same .08 bias the upper case precedes moderate.
Drive signs −1 and +1 select runaway and 0 selects reversal. Alarm
times are first indications per history, summarized by earliest and
latest. Stops count constrained substeps. Observed counts sampled
absolute misses and witnessed counts sampled angle or speed misses.
The corresponding upper-bound failures are unsafe_runs and outside.
