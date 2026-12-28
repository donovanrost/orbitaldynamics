# Independent tracker verification on the identity hold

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
