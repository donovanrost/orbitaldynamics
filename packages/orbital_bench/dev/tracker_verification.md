# Independent tracker verification on the identity hold

The [in-use camera trial](attitude_crosscheck.md#results-and-decision)
checks for hidden residuals and later changes on this hold.

## Registration before scoring

Keep the [matched L/T1](matched_estimators.md) filter, rate and drift
allocations, plant, frame conventions, 15,000 µdeg grant and shadow
authority. The independent bench measures the combined fixed rotation
at one scene. Only synthesis and scoring see truth. The gyro triad defines
the simulated body. No moving-field, mechanical payload or hardware claim.

### Optical measurements

Use [optical bench practice](https://ecss.nl/wp-content/uploads/standards/ecss-e/ECSS-E-ST-60-20C31July2008.pdf)
pp 44–45 and the [alignment report](https://pds-geosciences.wustl.edu/lro/lro-l-dlre-4-rdr-v1/lrodlr_1001/calib/alignment/dlre_alignment_report.htm)
§VI practical 2″ scale as context only. Synthesize active body-to-inertial
quaternions at identity and ±20° about X and Y. Each stationary pair
contains a body datum and tracker reading. Assume simultaneous full
attitudes from noncollinear optical references, so each relative
quaternion observes all three axes. Right multiply pose by the datum
systematic or by alignment then field, then independent Gaussian temporal
rotations. Draw independent signs per axis at ±2″ systematic common to
all batches, L alignment and independent L field amplitudes per site.
Keep the identity scene throughout acquisition and hold. Reference σ is
1″ per axis. Use separate random streams for bench, stationary gyro
and hold noise. Keep identical device parameters.

At each site normalize the mean of 64 hemisphere-aligned reference
inverse times tracker products. Define alignment by the five-site mean
and field by each relative deviation. Score both against noiseless
counterparts. The identity estimate alone corrects delivered fixes by
right multiplication with its inverse. Verify at identity with 256 fresh
pairs. Measure the corrected residual m and sample standard deviations
of the small rotations (twice quaternion vector, arcseconds). Reject
scatter above 1.25 times the combined σ, √2.44 cross or √1.64 roll.
This adds over five approximate standard errors at 255 degrees of freedom.
Reject incomplete, inconsistent or nonfinite evidence.

Admit ‖m‖ ≤ 1.90″, rounding up 1 + 3.77 √2.44 √(1/64 + 1/256)
for a 1″ incremental shift. The common datum cancels in verification
but transfers to the corrected attitude. By rotation triangle inequality
charge 2√3 + 1.90 + 0.50 arcseconds, rounding up to **C = 6.00″**
in norm. The last term covers five times √2.44/16 plus rounding and
small-angle margin. This is statistical, conditional on noise and
stability. Test actual principal angles independently. Use B = ceil(
6e6/3600 + 1e-5 × 180e6/π + 769) = 3009 µdeg. At the matched analytic
point e = 2000, k = 690 + 3009, Rv = 503, W = 637, K = 18009,
T1 gives final X = 30216, A₉ = 523 and E = **38219 µdeg**. Expect
nominal availability and failure under a hidden change after verification.

### Stationary gyro check

Use 16384 one-second endpoint readings per unit, both units, independent
of the filter. Preserve the L generator, initial device parameters and
nearest quantization. Compute Allan deviation as the RMS difference of
adjacent nonoverlapping m-second block means divided by √2. For m = 1,
128, 1024 the predicted L deviations in °/h are .30587, .03268, .01808.
Sum these variances before taking the square root:

- White plus approximate dithered quantization (.3² + .206265²/12)/m.
- Random walk (.03/60)²(2m²+1)/(6m) by summing squared triangular weights.
- Stationary colored bias .03² times the block variance less adjacent
  covariance, [m + 2 Σ (m−i) rⁱ − r((1−rᵐ)/(1−r))²]/m² for i = 1…m−1,
  r = exp(−.01).

Set upper screens .33, .050, .040 °/h respectively per axis. Allow
about 8%, 53%, 121% slack as block counts fall to 16384, 128 and 16,
over four times 1/√(2(n−1)) relative scatter for independent Gaussian
blocks. Correlation and coarse quantization limit this heuristic.
Require at least one nonzero adjacent increment ≤1.000001 µrad/s
per axis. Intermediate noise can escape. Test actual rate coverage.
Check both used gyro channels every tick, midpoint and endpoint ages
above their nominal .5 and 0 s by at most 1 ms. Reject timing failures
and suppress invalid evidence with unknown pointing. Preserve delayed
tracker fusion. No in-use drift detection is implied.

### Grid and verdict

Use 16384 seeds per distinct optical calibration cell at verification,
then 0–255 for gyro records and both monitor settings of each closed
loop. Reuse identical ground records. Vary one input at a time.

- Nominal, prior nominal and high alignment or field before fit, 4×
  identity-only field, reference temporal 2″, tracker temporal prior
  nominal and high, and incremental 1″ before verification.
- After verification force exact C on X, Y, Z and diagonal with random
  signs. For 1.01, 2, 4, 8, 32, 64 times C use a signed diagonal
  separately before and after verification. Synthesize device rotation
  as desired residual times fitted rotation. Also stress common datum
  ±5″ per axis. No injection descriptor enters replay.
- ARW .005/.0397/.17, instability .03/.1/.3/3, walk 0/.03/.3/3,
  quantization 0/1/2/10 µrad/s, gyro lag 0/1/10 ms, tracker delay
  0/.3/1.5 s, nominal two and ten lost samples from 361 and ten
  from 360 for full delivery loss.

Use two-sided 95% Wilson intervals. Require upper ≤ .003 for optical
cap misses among admissions, zero admissions beyond C before verification.
Empty exposure is unavailable. Require lower ≥ .95 nominal and inner
admission and nominal and boundary execution among independently
eligible runs. Keep matched nominal screens and both continuous windows
(eight substeps, depth 12), zero unresolved, angle, speed, hard validity,
conditional dropout drift or permissive failures and pooled valid AKE
miss fraction ≤ .003 against k and grant. Require zero Rv misses on
admitted noise and timing cases. Report refusal separately. Any silent
admission beyond C fails even before a grant breach. Report first k,
envelope, grant and permissive crossings. Overall go requires all gates.
Separately evaluate a stable device within datum bounds by excluding only
post-verification beyond shifts and 5″ datum. Neither verdict changes authority.

Require exact replay, prior reports and fixtures, Linux x86-64 rows and
representative bytes, standalone, local and two-worker seed zero nominal,
diagonal boundary and refusal in both arms. Keep matched performance
screens, seven alternating warmed medians, original paired regression
≤ max(1%, 5 ns/tick), guarded ≤ L + 50 ns/tick, zero walk allocations,
linked hot driver plus step ≤ 8192 B. Report setup, state and one-off
measurement cost separately.

## Results and decision

**Overall no-go. Keep the supplied estimate and shadow-only decisions.**
The conditional scientific screens passed for a stable device with the
declared body datum. A change after verification escaped on the very
first beyond-limit point. The in-use tracker and rate measurements
cannot distinguish a constant offset at initialization from a different
initial attitude. A common reference error also survives verification.
Require independent in-use attitude evidence tied to the body or
payload before reconsidering this limitation.

### What the bench observed

Across 17 cells of 16,384 seeds each, all nominal, local-defect, old
and high pre-fit alignment and field, and inner shifts were admitted.
Each had zero cap misses (upper Wilson endpoint .000234). Maximum
corrected norm was 4.245″ nominal and 5.064″ for the incremental shift.
Across these cells the panel mean and worst site deviation differed
from noiseless values by at most 3.797″ and .869″ respectively. The
panel mean absorbs any common field offset. Neither metric verifies
unsampled scenes. The calibration tests assume the same body axes
and field during use, including the initial acquisition transient.

The two tracker temporal stresses and doubled reference noise were
refused throughout. Each absolute pre-verification shift from 6.06″
through 384″ was refused in all 16,384 cases. No coverage inference
from these empty sets. At ±5″ common systematic all 16,384 were
admitted and **all exceeded C**, reaching 9.429″. The common reference
error is present on both sides of the verification comparison.

### Closed loop

The 44 cells gave 22,528 histories. Counts below are per monitor setting.
Both settings agreed on the outcomes. At nominal and each boundary
orientation all 256 eligible runs executed (Wilson lower .985216).
The nominal median E was 35,755 µdeg, with k = 3,699. Median true AKE
at 360 s in µdeg was 995 nominal and 1,667, 1,699.5, 1,699 and 1,693
for X, Y, Z and diagonal at C. Each had 5,120 continuously screened
holds across the two windows. The inner shift and each pre-fit error,
including the local defect, also executed in 256/256.

In the conditional subset, 4,608 of 9,472 histories had valid exposure.
All 4,608 were eligible and executed. The rest were suppressed. There
were zero k or grant misses in 1,695,349 valid samples, zero drift
misses in 9,984 comparable samples, zero angle or speed misses or
unresolved intervals in 92,150 screened holds, zero Rv or K misses
in 92,124 valid controlled holds and no hard validity or permissive
failures. Pairing did not alarm in this subset.

| Hidden shift | Median AKE at 360 s (µdeg) | Above k at 360 s | Angle misses / 5,120 | Above grant at 360 s | Permissive / 256 executes |
|---|---:|---:|---:|---:|---:|
| 1.01 C | 1704 | 0 | 0 | 0 | 0 |
| 2 C | 3344.5 | 4 | 0 | 0 | 0 |
| 4 C | 6671.5 | 256 | 1375 | 0 | 0 |
| 8 C | 13333 | 256 | 2671 | 0 | 0 |
| 32 C | 53328 | 256 | 5120 | 256 | 256 |
| 64 C | 106665 | 256 | 5120 | 256 | 256 |

All these changes were silently admitted. The first k crossing lay
between 1.01 and 2 C (1,690 misses in 94,182 valid samples at 2 C,
seed 43 first at the 360 s assessment with 3,754 vs 3,699). Angle
containment and drift first failed at 4 C, including seed zero at
300 s for angle. No speed crossing. Grant and permissive crossings
lay between 8 and 32 C. At 32 C seed zero had 53,504 µdeg against
15,000. At ±5″ common datum all 256 executed with median AKE 2,415
and zero grant breaches. The silent cap violation still fails.

### Noise and timing

At nominal the medians of the largest of six axis deviations at
1/128/1024 s were .30838/.03553/.02229 °/h. Both elevated ARW,
all elevated instability, both elevated walk and both coarse quantizer
points were refused on all seeds. At instability 3 the median maximum
128 s deviation was 1.958 °/h. At walk 3 the 1024 s value was 1.130.
The 10 µrad/s lattice exceeded the 1 µrad/s screen. The corresponding
[prior paired escapes](matched_estimators.md#fixed-tracker-errors)
were 196/3,454, 11/4,962 and 226/4,000 valid holds. Here there was
no admitted exposure at these levels. Refusal establishes no rate
accuracy, isolation, or coverage of intermediate values. Recheck after
noise, timing or thermal changes. This stationary test cannot detect
changes after characterization or recover a unique noise spectrum.

Zero walk and unquantized readings passed. At 10 ms the timestamp
check suppressed every hold despite passing the stationary check.
Zero and 1 ms passed. Tracker delays 0/.3/1.5 s all gave 256 eligible
executes. At 1.5 s one earlier assessment lacked coverage. Losing
samples 361–370 left a pending fix, hence no comparable drift samples.
Moving loss to 360–369 gave 2,560 comparisons with zero misses. An
initial grid accidentally repeated this latter loss twice. Restoring
the registered 361 start and rerunning changed only the corresponding
loss rows and their order.

### Reproduction and replay

Run from the repository root. The two text reports preserve the seed,
first misses and denominators. Optical angles and the closed-loop
residual and verification norms use millionths of an arcsecond. The
three deviation columns and minimum-increment diagnostic are maxima
across axes and units in millionths of °/h and µrad/s respectively.
A missing time is 999. As in the matched study, arw- is the old nominal
.0397. VERIFIED_SLICE = 0…7 selects contiguous eighths of both grids
for emulation. Compare sorted data rows with one copy of each header.

```sh
cargo build --release --locked --offline -p orbital_bench_observation
bin=target/release/observation_record
dir=$(mktemp -d)
"$bin" optical > "$dir/optical"
"$bin" verified > "$dir/verified"
python3 packages/orbital_bench/dev/verification_summary.py "$dir/optical" "$dir/verified"
"$bin" verified "$dir"
"$bin" matched "$dir"
tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
cargo test --release --locked --offline -p orbital_bench_observation --bin observation_record bench_cost -- --ignored --nocapture
for tape in matched-L-nominal-1 verified-nominal-1; do
  SENSOR_INPUT="$dir/$tape.in" OBSERVATION_TIME=1 cargo test --release --locked --offline -p orbital_bench_observation --test observation_cost
done
python3 packages/orbital_bench/dev/field_stack.py target/release/orbital_bench_observation matched
python3 packages/orbital_bench/dev/field_stack.py "$bin" verified
```

Sensor selector 23 adds 284 bytes before the plan. The optical section
contains a little-endian u32 verification count, fitted quaternion,
verification vector and three standard deviations. Each of two gyro
sections contains a u32 count and three-axis minimum positive increments
followed by deviations in ascending block order. All measurements are
little-endian binary64. Replay validates the summary and recomputes
admission. It trusts the supplied measurement provenance and batch
timing. It cannot authenticate or establish freshness of a stored bench
record. Refused evidence breaks gyro history and invalidates pointing.
The tape contains neither truth nor a scenario-specific refusal flag.

Every run replayed exactly. The original 22,016 and matched 139,264
rows reproduced byte for byte. Seed zero nominal, diagonal C and
pre-verification 2 C in both monitor settings agreed standalone,
locally and on two loopback workers. Only the [six digest pairs](../native/observation/fixtures/verified.sha256)
are retained. Linux x86-64 Rust 1.100 reproduced the twelve files.

### Host measurements

On arm64 Rust 1.101 release, borrowing the result directly and reusing
caller frame storage reduced the playback driver from 4,960 to 2,224 B.
The linked step remained 5,888 B, giving **8,112 B** with the driver,
down from 10,848 B. This excludes outer setup, panic and system memory
primitives. Replay setup, decode and construction frames were 7,520,
6,176 and 3,776 B respectively. The step has just 80 B of headroom
in this build. No combined replay or target stack claim follows.

The seven-run median optical pass including synthesis took 105.14 µs,
and both stationary records took 11.21 ms. Individual recorder frames
were 1,120 and 1,088 B. Filter plus pair stayed at 1,272 B. Inclusive
walk storage grew by 40 B to 8,000 B, excluding offline records.
No walk allocations. Filter propagation, update and two-tick replay
medians were 128.17/297.56/454.80 ns and paired 163.19/333.07/493.32 ns.

Seven alternating warmed runs per binary, each summarized by the median
of seven medians, measured original paired playback at 591.64 ns/tick
before (591.53–591.87) and 546.38 after (545.94–551.44). This includes
the change from consuming to borrowing samples. Alternating L and guarded
recordings on the new binary gave 551.10 (550.88–551.33) and 548.74
(548.18–549.08) ns/tick, a difference of −2.36 ns/tick. These are
whole walks on different recordings. They do not isolate multiplication
cost. In a separate 1,400-assessment guarded run the median and peak
were 2,500 and 25,250 ns. No deadline inference.

### Post-registration noise diagnostic

All elevated registered gyro points were refused. To probe the gap
between nominal and refusal, keep every threshold and gate unchanged.
Vary one term at a time. For target deviation d, nominal variance v
and coefficient b of the squared parameter p in the registered formula,
use √(p² + (d²−v)/b). At 128 and 1024 s target 90% of the screens,
.045 and .036 °/h. At 1 s nominal already exceeds 90% of .33, so
target .315 °/h between nominal and the cutoff. Rounding gives ARW
.005155 °/√h, instability .05946 °/h and walk .10546 (°/h)/√h.
Repeat both arms over seeds 0–255. Report admission and misses among
valid exposures separately from the original verdict. No level search.

Run `"$bin" grey > "$dir/grey"` and pass that file as the second
argument to the summary instead of the registered closed-loop grid.

| Changed term | Admitted / 256 | Valid AKE samples | Valid Rv and K holds | Continuous holds |
|---|---:|---:|---:|---:|
| ARW | 256 | 94,180 | 5,117 | 5,120 |
| Instability | 162 | 59,594 | 3,239 | 3,240 |
| Walk | 44 | 16,190 | 879 | 880 |

Both arms gave these counts separately. Every admission executed.
Among admissions there were zero AKE misses against k or grant,
zero Rv, K, drift, angle or speed misses, zero unresolved intervals
and zero permissive outcomes. The walk sample is small (44/44 eligible
executes, Wilson lower .9197). These results apply only to the three
points. The screen admits some devices outside the assumed noise
basis and cannot establish coverage for all admitted devices.
