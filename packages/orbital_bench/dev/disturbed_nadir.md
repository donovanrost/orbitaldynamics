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
