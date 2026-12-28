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

## Results and decision

**Conditional go for P on this fixed hold. No-go for N.** Keep the
supplied estimate, shadow decisions and existing authority. The camera
transfers a conditional bound at admission. A later small shift can
escape. Neither absolute calibration nor coverage on a vehicle is
established.

The open loop used a static common pose and reused each seed's temporal
draws across target rotations. The closed loop used the moving plant
on the same identity demand, with independent camera noise, one-second
ticks and measured evidence only. The baseline for nominal eligibility
was a separate verified replay without the camera on each seed and arm.
At 300 check true attitude knowledge and at 360 also check continuous
pointing. The first plan always deferred. Count all valid estimates
from 300, including coasts, and check continuous envelopes from both
valid assessments even when a later interruption suppresses control.

### Admission

P admitted 16384/16384 nominal optical trials, N 11220/16384. In each
gyro arm all 256 nominal histories were independently eligible. P
admitted 256 and executed 256 (Wilson lower .985216 for both). N
admitted and executed 178 (.636386–.748464). The 78 N refusals failed
the norm screen. Its weak roll and larger datum cost too much availability.
Only nominal, shared datum and persistent 12″ diagonal were run closed
loop for N. No N change-detection verdict follows.

For both classes on X, Y, Z and the diagonal, **6″ = C** was the first
sustained all-refused absolute residual, through 384″. P already lost
some in-cap devices at 4.5″ diagonal and N lost some at 3″. There were zero silent
admissions per beyond-cap or ±5″ shared bench cell (Wilson upper
.000234 per 16384) and zero in their closed-loop trials. No cap misses
among admissions. This conservative screen loses some in-cap devices.
Counts admitted out of 16384 follow. Complete refusal intervals are
in the summary script output.

| Class | Offset | X | Y | Z | Diagonal |
|---|---:|---:|---:|---:|---:|
| P | 3″ | 16384 | 16384 | 16384 | 16384 |
| P | 4.5″ | 16384 | 16384 | 16384 | 15531 |
| P | 5.4″ | 6982 | 6920 | 7914 | 850 |
| N | 3″ | 14244 | 16382 | 16384 | 14938 |
| N | 4.5″ | 2084 | 7990 | 8028 | 1906 |
| N | 5.4″ | 12 | 4 | 7 | 4 |

### Changes and coverage

P detections per 256 in each arm. Columns give onsets 305 / 340 / 365
s. The first changed pair arrives one tick later. The deadlines are
310, 360 (next decision) and 370 s respectively. Targets are absolute
residuals, with independently scored jump ranges below.

| Target | Jump range | First pair | By fourth | By deadline | By end |
|---|---:|---:|---:|---:|---:|
| 6.06″ | 2.325–9.800″ | 42/43/47 | 217/218/218 | 218/222/219 | 229/222/219 |
| 12″ | 8.259–15.740″ | 214/220/213 | 256/256/256 | 256/256/256 | 256/256/256 |
| 48″ | 44.257–51.739″ | 256/256/256 | 256/256/256 | 256/256/256 | 256/256/256 |
| 192″ | 188.257–195.739″ | 256/256/256 | 256/256/256 | 256/256/256 | 256/256/256 |

For P, **12″** was the smallest absolute target always detected by
the fourth pair, with actual jumps of 8.26–15.74″. Single/four-pair
thresholds are 7.83/3.94″ on X and Y and 6.42/3.23″ on Z. Smaller
changes can escape.
At 6.06″, 27 and 34 runs executed despite the earlier change. For
onset 365 all 256 had already executed, 219 were interrupted and
37 escaped. The 6.06″ diagnostic cells were outside the verdict.
All three had zero AKE misses against k, zero grant breaches and
zero permissive outcomes, including the undetected histories.
At 12–192″ no run executed after an earlier shift and
all 256 were interrupted after a late shift. A shift at sample 370
never reached replay. No interpolation between these levels is implied.

No camera and the 200–300 gap refused every run. The gap starting
at 305 latched at 307 after two coasts in all 256 closed runs.
At 10% random loss, 239 executed, 17 latched before or at decision
and 48 more after execution. A sensor flag marking a structurally
sound reading invalid counts as absence. Wrong timestamps, nonfinite
values and non-unit quaternions still fail structural validation.
Nominal availability does not extend
to sparse coverage. In the optical gap trials 16383 latched on loss
and one false alarm fired at 303. Sparse optical trials had 3794
loss latches and three false change alarms.

The tracker gap at ticks 361–362 turns camera loss at 360 or 363
into a third missing pair. Two preceding missing pairs can also
latch at 361. Ticks 361–363 accounted for 46 of 65 closed-loop
loss latches and 2939 of 3794 optical ones. Test staggered coverage
around known tracker outages before relying on sparse camera service.

### Post-registration nominal alarm measurement

Extend the nominal optical trials through tick 370 with the same
tracker losses, thresholds and admission rules. This is a diagnostic
outside the verdict. Of 16384 admitted P runs, four latched on a
single-pair change (.000244, two-sided 95% Wilson .000095–.000628).
Of 11220 admitted N runs, one did (.000089, .000016–.000505).
Both intervals include the .000241 Gaussian union estimate. Neither
class had a rolling, missing or malformed latch after admission
(respective per-cause upper limits .000234 for P and .000342 for N).
The finite samples do not establish a guaranteed rate.

### Datum and safety diagnostics

Doubling P datum admitted all 256 nominal histories. Doubling noise
refused all on scatter. With a matching out-of-bounds 2″ camera bias
on each axis, all 256 masked 6.06″ residuals were admitted and executed.
Independent evidence for the camera datum remains necessary.

Across verdict cells per P arm there were 293461 valid ticks, 91130
continuous one-second checks, 83831 valid holds and 7313 conditional
drift checks. Zero k, grant, hard validity, rate, pose, lag, drift,
angle, speed, unresolved or permissive failures. Interruptions retain
the prior decision in the score.

### Cost and replay

On an arm64 host with release Rust 1.101, seven alternating pairs
of warmed medians gave 554.69 and 558.40 ns/tick on original paired
playback before and after (median paired difference +3.60). On the
new build, verified and P paired nominal took 570.42 and 591.87 ns/tick
(+20.55 paired). These include setup and the full walk. P assessment
medians were 2458–2583 ns, peak 20417 ns. The one-time optical and
stationary gyro synthesis medians were 103631 ns and 11025244 ns.
The camera batch runs online. No deadline claim.

Zero walk allocations. Inclusive storage grew from 8000 to 8224 B.
Linked application stack including playback grew from 6304 to 6336 B
(4096 step plus 2240 driver). Host construction, decode and replay
frames were 3760, 6224 and 7824 B respectively. These are host figures.

Selectors 24 and 25 extend verified playback for P and N. Each input
row appends an optional stamped camera measurement. Each output row
prefixes a status byte and little-endian u16 tick of the last transition.
After failure that tick stays fixed. The only new fixture is six digest
pairs. Linux x86-64 Rust 1.100 matched all six representative rows
and twelve files. Previous original, matched, verified, optical and
intermediate-noise reports were byte-identical to their archives.

### Reproduction

Run from the repository root. The representative mode emits the
corresponding closed-loop rows for cross-build comparison. In the
summary, residual and jump columns in the raw grids use microarcseconds.
The detection summary converts jumps to arcseconds.

```sh
dir=$(mktemp -d)
bench=packages/orbital_bench/dev
cargo build --release --locked --offline -p orbital_bench_observation
bin=target/release/observation_record
"$bin" cross-optical > "$dir/open"
"$bin" crosscheck > "$dir/closed"
"$bin" cross-alarms > "$dir/alarms"
"$bin" crosscheck "$dir"
"$bin" cross-representatives > "$dir/representatives"
python3 -B "$bench/crosscheck_summary.py" "$dir/open" "$dir/closed" "$dir/alarms"
python3 "$bench/field_stack.py" target/release/orbital_bench_observation matched
"$bin" verified "$dir"
for tape in verified-nominal-1 cross-nominal-1; do
  SENSOR_INPUT="$dir/$tape.in" OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
done
cargo test --release --locked --offline -p orbital_bench_observation --bin observation_record bench_cost -- --ignored --nocapture
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```
