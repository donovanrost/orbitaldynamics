# Independent in-use attitude reference on the identity hold

## Registration before scoring

Retain the [verified L/T1 study](tracker_verification.md), both gyro
monitor settings, 6″ residual cap C, B = 3009 µdeg and all grants.
Use only measurements for replay. Keep truth in synthesis and independent
evaluation. No fusion of the second source, change in authority or
extension to moving scenes.

Model a payload camera with non-collinear stars and X boresight,
orthogonal to the tracker's Z. Assume a separate optical solution tied
directly to the simulated payload/body triad, sharing no equipment,
session, data or random stream with the tracker bench. For context see
[instrument stellar referencing](https://ntrs.nasa.gov/citations/20160001374)
and [timing and relative alignment](https://ntrs.nasa.gov/citations/19950021358).
These are synthetic requirements. [Stability and repeatability](https://ntrs.nasa.gov/citations/20210008536)
do not establish an absolute datum.

Right multiply body-to-inertial attitude by a fixed rotation signed at
the datum limit per axis, then independent Gaussian rotation noise.
Precision P uses .25″ per axis and σ = (1,1,1)″. Narrow N uses .5″
and (6,1,1)″ to model weak roll. Pair with the corrected tracker
at 1 Hz, sample k−1 delivered .3 s later for tick k. A common left
rotation cancels in corrected tracker inverse times camera. Catalogue,
inertial frame or shared reference errors may escape completely.

### Statistical screen

Require 256 contiguous pairs from samples 44–299 at tick 300, plus
existing bench and gyro admission. Require valid finite near-unit
quaternions and exact tags. Take twice the hemisphere-aligned relative
vector in arcseconds, rejecting components above 1024″ in magnitude.
With tracker σ = (1.2,1.2,.8)″ combine independent deviations in
quadrature to get s. Require sample deviations ≤ 1.25s. Form per-axis
bounds from absolute mean plus datum cap plus u = 3.77s/16 plus .01″
for linearization and rounding in this range. Require norm ≤ C. For
a constant offset the Gaussian union estimate for missing a noise
bound is ≤ .000490 per batch. This is conditional, not a guarantee.

Freeze the mean. Test absolute changes from it every pair against
5s√(257/256) and over four consecutive pairs against 5s√(65/256).
A union bound over at most 420 scalar comparisons gives ≤ .000241
nominal false alarms under the Gaussian approximation.

| Class and axis | s (″) | u (″) | Single (″) | Four (″) |
|---|---:|---:|---:|---:|
| N X | 6.11882 | 1.44175 | 30.65381 | 15.41610 |
| P X and both Y | 1.56205 | .36806 | 7.82549 | 3.93552 |
| Both Z | 1.28062 | .30175 | 6.41562 | 3.22648 |

At zero mean noise and fit error, enumerate eight relative sign
patterns against ±2″ per axis. P passes 8/8 (worst norm 4.947″).
N passes 5/8 (worst 6.496″). Expect substantial N refusal.

Use verified warm-up through 299. From 300 suppress validity and control
on latched failure. Check before fusion. Withhold missing pairs after
admission, reset the four-pair history and coast for at most two ticks,
including joint losses. Latch on the third, a failed test or malformed
evidence. Record first cause and tick. Report 300 and 360 separately.
An interruption cannot revoke a previous shadow execute. Monitoring
does not renew the absolute bound.

### Grid and decision

Use 16384 optical seeds per class for nominal, shared ±5″ bench datum
and absolute residuals .5, .75, .9, 1, 1.01, 2, 4, 8, 32, 64 times C
on each axis and diagonal. Reuse noise and fits. Report earliest
all-refused and first sustained all-refused level. Treat exact C within
1e−8″ as boundary. Require two-sided 95% Wilson upper ≤ .003 silent
admissions per beyond-cap or shared datum cell over all trials. Report
misses among admissions separately. Require zero such admissions in
closed loop.

Run seeds 0–255 in both arms on P and on N nominal and representative
refusals. Extend N to all cases if nominal passes. Require Wilson lower
≥ .95 for nominal admission at 300 and execute at 360 among independently
eligible runs. For P also test the following.

- Set absolute diagonal targets 1.01, 2, 8, 32 times C from sample
  305, 340 or 365. Record actual jump, detection by first and fourth
  available pair and by window end. Require detection by fourth at
  2, 8 and 32 with zero grant or permissive breaches.
- Remove camera entirely, at ticks 200–300, from 305 through 310,
  or independently with probability .1 after 300. Check coverage rules
  in open and closed loop. Require refusal without camera.
- Diagnostics outside verdict include 1.01 shifts, 32C at sample 370,
  doubled camera datum or noise, and persistent 1.01C diagonal masked
  by matching 2″ per-axis camera bias.

Keep inherited continuous checks on granted windows (eight substeps,
depth 12), zero angle, speed, unresolved, hard validity, Rv/K, drift
or permissive failures and pooled valid AKE misses against k ≤ .003.
Separate refused and invalid exposure. All gates required per class.
Seven alternating warmed release medians, original paired regression
≤ max(1%, 5 ns/tick), P ≤ verified + 50 ns/tick, zero walk allocations
and linked driver plus step ≤ 8192 B. Require prior identity and
Linux x86-64 representative rows and bytes. Compare standalone, local
and two-worker seed zero P nominal, persistent refusal and mid-window
latch.
