# Braking faults in the recorded observation

## Registered host study

Keep the [observation](observation.md) plan, fixes, one-second cadence,
inertial reference and 300/360 s shadow requests. Replace the recorder's
axial integrator with the [three-axis plant](../../orbital_attitude/docs/closed_loop.md#model-and-checks).
Only the simulator and scorer have truth. Record each run anew, including
later measurements, then replay its fixed messages. Keep the nine original
selectors as separate fixed-input controls. No guidance, estimator,
unloading, executive, device, recovery change or operational claim.

Use the original axial inputs as a control. Compare against the analytic
trajectory at every sample to 1e−12 rad and rad/s and 1e−15 N m s,
command fields to 1e−12 N m and discrete, navigation and shadow outputs
exactly. Across all runs require inertial momentum drift ≤ 1e−10 N m s,
quaternion squared norm error ≤ 1e−12, no true capacity excess and per-wheel
impulse closure ≤ 1e−15 N m s per hold. Require rejection of a simulated
stop bypass. Use eight RK4 substeps per segment and repeat representative
runs at sixteen. Report discrete changes. The
[wheel model comparison](https://hanspeterschaub.info/basilisk/_downloads/17eeb82a3f1a8e0b8617c8b8284303ed/Basilisk-REACTIONWHEELSTATEEFFECTOR-20170816.pdf#page=13)
tests blocking outward torque at the speed limit. The existing plant
also splits integration at the actual instant of each stop.

## Selection before injection

Pilot undisturbed runs only. Start at rest about (1,2,−2)/3 at 20, 30,
45 or 60 degrees. Preload X by 0.5, 0.6, 0.7 or 0.8 times capacity.
Use 64 paired seeds numbered 0–63 with separate SplitMix64 streams for
attitude, rate and wheel errors. Normalize [1, δθ/2] and right multiply
the true quaternion. Uniform component half widths are 20 microdegrees,
1e−7 rad/s and δ = 1e−4 N m s respectively. Check the 50 microdegree
knowledge bound. Keep the recorded orbit draws unchanged.

Brake onset B is the first negative achieved mean body torque dot
pre-hold rate after acceleration. P starts the hold ending at highest
absolute wheel load during the first consecutive braking episode. Use
B+3 if P is earlier. Compute both per seed on the undisturbed run.

For the margin case require every seed to avoid stops, reach 85–97% peak
load during braking, settle by 240 s and retain defer then execute.
Minimize median remaining margin. For the stress control pick the smallest
preload with a stop in every seed. Break ties by smaller angle.
Allow one documented grid extension if necessary. Freeze both before scoring.

## Matrix and scoring

Per load and seed run the control and fifteen faults.

- Miss publication at B, P or P and P+1. Keep the computed command and
  advance the caller but apply zero without starting recovery.
- Starting at B or P delay feedback by d = 1, 2 or 3 ticks for five ticks.
  Deliver nothing for d ticks then sample k−d at k. Drop the backlog and
  restore current delivery at tick five.
- Starting at B or P lose 1, 3 or 6 consecutive messages.

Keep estimates current. Check the [baseline](../../orbital_attitude/docs/capacity_recovery.md)
independently. Use the newest delivered message, inclusive two-second
freshness, immediate acquisition and two consecutive usable ticks after
interruption. Reject raw excess without clamping. Require zero commands
during suppression and recovery, explicit causes, no policy violations
and no integration errors. Exercise bad clocks, duplicate, invalid,
nonfinite, signed excess and interrupted recovery.

Count actual stops with first time and wheel, excess readings separately,
suppressed and recovering holds, causes and longest interruption.
An active hold is exposed if selected feedback differs from truth by
more than δ + 1e−15 N m s or published impulse exceeds actual headroom
by over 1e−15 N m s. Count physical false resumes only on exposed
transitions back to active. Report the first input and output differences
from paired controls by tick, field and byte, including no difference.

Settle at the earliest sample staying within 0.05° through 370 s with
at least 60 s remaining. Keep censored runs in order statistics. Report
Wilson 95% intervals for run fractions. Measure sign-independent true
attitude error at 360 s and peak and RMS over 360–370 s inclusive.
Count execute outside tolerance at the decision and anywhere in collection
separately. Shadow assesses knowledge, with no access to tracking truth.

For consecutive current samples subtract published limited impulse from
the measured wheel momentum change. Flag magnitudes above 2δ + 1e−15 N m s.
Count detections on truncated impulses, false positives otherwise and
missing coverage. Test a gross jump and identical readings from a stopped
wheel and a biased sensor under zero torque. This residual shares the
sensor. [Fault isolation](https://backend.orbit.dtu.dk/ws/portalfiles/portal/128884088/ACA16_0095_FI.pdf#page=6)
requires evidence that separates causes.

Investigate independent wheel observation only if a margin fault run
shows a physical false resume, suppression at a true stop or active
exposure and the residual has a blind spot or misses an event. Otherwise
defer and study braking budgets. Stress alone cannot trigger this decision.
Reject reliance on the residual alone for any miss or overlap.

## Verification and budgets

Replay every run byte exactly in process. Regenerate seed zero in each
cell against committed SHA-256 digests (≤64 KiB beyond replaced axial
fixtures). Require identical bytes standalone, locally and on each of
two loopback workers, one lane and single jobs then two lanes and shuffled
pairs. Require exact outputs on Rust 1.91 and 1.100 debug and release.
Other math profiles retain the [observation tolerances](observation.md#evidence-and-limits)
and exact discrete results. Deny truth reads and check plant isolation.

Release screens are 1 µs/tick, 2 ms per replay, zero portable allocations,
16 KiB caller with scratch and messages, 5 ms per recording, 60 s for
the grid and 10 cases/s per placement. Report frames and ETF bytes.
Investigate axial increases over 15 ns/tick. Compare the existing closed
loop before and after in ABBA order, requiring no slowdown beyond spread.

## Frozen pilot selection

The undisturbed grid selected **45° with 70% positive X preload** for
margin. Peak fractions ranged from 0.955508 to 0.955615 (median 0.955565).
Every seed avoided stops, settled by 82 s and preserved both recommendations.
The next qualifying median was 0.942893 at 60° and 60%. At 30° and 80%
even the minimum exceeded 0.97. Only **60° with 80% positive X preload**
hit capacity in 64/64 trials. At 45° and 80% it was 63/64 and at 60°
and 70% it was 58/64. All other cells avoided stops. No extension.
For this geometry the X load can peak before braking. Use the registered
fallback when the within-episode maximum is too early.
