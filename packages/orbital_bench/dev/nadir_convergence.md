# Navigation history at moving acquisition

## Registration before scoring

Repeat the [moving observation](moving_nadir.md) on its original white receiver,
stand-in attitude, prior-only clearance plan and deterministic J₂ arc. This
host study changes no authority. The prior counts zero. Require **two accepted
corrections before** the acquisition tick. This is the smallest increase over
the single update behind the earlier diagnostic misses. With independent
equal-variance measurements of a static scalar, the variance would fall from
R/2 to R/3. That motivates the experiment but guarantees no rate accuracy.
Count ignores prior quality. The filter adds 6e−10 km²/s² of velocity variance
per minute against measurement variance 2.5e−9, while truth has no process
noise. We do not use filter covariance as a calibrated error distribution.

Keep the original ungated acquisition at 120 s (E). For L, extend hold to
120 s, shift the same 60 s slew, wait and ramp sequence to end at 180 s,
and predict its endpoint there. Both the 60 and 120 s fixes must have
been accepted. Still process the acquisition fix before delivery. Shortage
latches refusal, zero torque and unknown pointing. Later fixes cannot rescue
a refused plan. Keep expiry and all other checks, including unknown for a
collection crossing a new join. No jump or continuous clearance allowance
across an intervening update.

## Matched experiment

Use 16,384 new receiver seeds starting at 1,000,000. Score only the
pre-correction acquisition prediction against independent axes. Compare E,
L and a diagnostic restart D at 60 s using L's measured PV as prior with
P0 = R, then L's 120 s fix and the same 180 s query. D and E match in
history length. D and L share geometry and the last two measurements.
Record acceptance and ages, unavailable L trials and all component failures.
No resampling. For paired inference require every preceding correction
accepted in all arms, giving age 60 s. Report Wilson 95% intervals,
component RMS, nearest-rank p99 and p99.9, maxima, first and worst failures.

A failed trial exceeds any of 5,000 µdeg rotation, 1 µdeg/s rate or
0.1 µdeg/s² acceleration. Allow at most two failures per thousand reached
L acquisitions, as in the [navigation study](../../orbital_estimation/docs/navigation_derivatives.md).
Require fewer failures for L against both D (primary) and E, each with
two-sided exact paired McNemar p < 0.01, and smaller rate RMS than both.
Report E versus D descriptively. Flag geometry if the D/E rate RMS ratio
differs from unity by over 5%. These tests can support a contribution from
retained information. They cannot establish an exclusive cause.

## Closed loop and decision

Run E and L through 370 s on seeds 0–255 and separately 2,000,000–2,000,255.
Reproduce the original E results. For L require zero misses of the same
three limits separately on every supplied nadir second and every diagnostic
left limit from acquisition onward, including after missing corrections.
Compare 360 s availability, refusals, time tracking (250 versus 190 s),
settling, tracking and wheel margins. Keep acquisition losses in the
denominator. Require zero permissive differences and a two-sided 95% Wilson
lower endpoint ≥ 0.95 among independently eligible runs in each L block.
Empty or always-defer fails.

Replay seed zero L and five challenges. Gated E, missing 60 s, rejected
120 s and all missing must refuse at acquisition. All missing still expires.
Missing 180 s must supply the exact pre-update prediction and pass screening.
Preserve original tapes. Require exact standalone, local and two-worker replay,
Linux x86-64 regeneration and under 20 KB new fixtures. Retain the original
[cost limits](moving_nadir.md#9-budgets-m1-seven-alternating-warmed-release-medians-host-screens-only)
and numerical tolerances. Measure fixed, E and L together and report Monte
Carlo cost per seed. Go requires every L, causal, replay and budget check.

## Results and decision

**Go within this host experiment.** Requiring two previous corrections
removed the observed acquisition misses at a cost of 60 s of tracking
and two of 256 original collection opportunities. Keep the baseline and
shadow-only authority. Test prior quality, correlated receiver errors and
independent dynamics before extending this result. A covariance criterion
would need calibration against the actual process and measurement errors.
Keep collections spanning another update unknown until an innovation bound
covers pose and rate jumps and continuous clearance.

### Retained information

Of 16,384 attempts the receiver rejected 39 first, 19 second and 27
restart corrections. Prediction age counts at 60 / 120 / 180 s were
16,345 / 39 / 0 for E, 16,365 / 16 / 3 for L and 16,357 / 27 / 0 for D.
L refused 55 histories. Three of those hypothetical predictions exceeded
the rate screen (seeds 1000319, 1002455 and 1009963, worst 1.695766 µdeg/s).
Of 16,329 reached L predictions, none failed (95% Wilson upper 0.02352%).
The worst reached rate was 0.986937 µdeg/s, just 1.3% below the screen.
A modest increase in velocity noise or correlation could reverse the result.
Repeat the paired test with those errors and independent dynamics before
drawing a broader conclusion.

Among 16,309 fully matched histories, only rate failed. RMS and nearest-rank
quantiles use µdeg and successive time derivatives. The last column gives
the seed of the maximum.

| Arm | Component | RMS | p99 | p99.9 | Maximum | Seed |
|---|---|---:|---:|---:|---:|---:|
| E | Rotation | 259.518 | 652.225 | 856.259 | 1009.492 | 1007687 |
| L | Rotation | 206.178 | 518.886 | 661.472 | 773.808 | 1000238 |
| D | Rotation | 259.245 | 650.224 | 850.897 | 1152.179 | 1000238 |
| E | Rate | 0.409508 | 0.878438 | 1.072837 | 1.288761 | 1009093 |
| L | Rate | 0.325703 | 0.698334 | 0.860938 | 0.986937 | 1012447 |
| D | Rate | 0.410723 | 0.881383 | 1.085751 | 1.311957 | 1000238 |
| E | Acceleration | 0.000664 | 0.001713 | 0.002171 | 0.002619 | 1002599 |
| L | Acceleration | 0.000527 | 0.001349 | 0.001703 | 0.002101 | 1005240 |
| D | Acceleration | 0.000666 | 0.001698 | 0.002151 | 0.002464 | 1005240 |

D had 44 failures (95% Wilson 0.2010–0.3620%, first 1000238), E had
45 (0.2063–0.3690%, first 1000067) and L had zero (0–0.02355%).
Exact paired p was 1.14e−13 for D versus L and 5.68e−14 for E versus L.
E versus D had 45 and 44 discordant trials, p = 1. The D/E rate RMS
ratio was 1.003. Retaining older information contributed to accuracy at
fixed geometry. This does not exclude other causes. The
[scorer](../native/observation/src/nadir/convergence.rs) prints each
exceedance, including unmatched trials, in E, L, D order (0, 1, 2).

### Closed-loop cost of waiting

All blocks retained 256 opportunities. Each acquired run settled by its
start. The original control reproduced both rate misses (48 and 144) and
all original maxima. The fresh control had no misses. Both controls
executed 256 times. L lost seeds 47 and 194 to receiver rejection at
60 s and fresh seed 2000044 at 120 s. Seed 45 rejected the 180 s fix
and still acquired. The acquisition rule tests earlier history only.

| L block | Execute | Wilson lower | Rows | Rotation peak | Rate peak | Acceleration peak |
|---|---:|---:|---|---:|---:|---:|
| Original | 254 | 0.97197 | 48,514 supplied | 562.047 | 0.731719 | 0.001494 |
| Original | | | 1,016 diagnostic | 562.059 | 0.776762 | 0.001620 |
| Fresh | 255 | 0.97821 | 48,705 supplied | 565.229 | 0.782606 | 0.001685 |
| Fresh | | | 1,020 diagnostic | 620.058 | 0.849082 | 0.001867 |

Zero misses in either L split. All runs deferred at 300 s. No permissive
differences, unresolved intervals, clips or stops. Across 82,458 L
containment checks, relative error stayed below 494 µdeg and true-nadir
pointing error below 593 µdeg. Sampled peak Motion / nadir errors in µdeg
were 23,031 / 1,177 and 23,020 / 1,075 for E, 186 / 1,178 and
173 / 1,134 for L (original then fresh, rounded). L has an extra minute
for initial offset decay. Both arms retained over 0.011854 N m and
0.118550 N m s of wheel margin.

### Replay and cost

Selectors 7–12 are late nominal, gated early, missing first, rejected
second, missing acquisition and all missing. The four expected refusals
latched with zero torque and unknown pointing. The complete outage expired
and inhibited at 360 s. Missing acquisition supplied the bit-identical
prediction and executed. All walks replayed exactly. Standalone, local
and two loopback workers agreed on all 13 selectors. File and Port matched
with network and fixture reads denied. Linux x86-64 Rust 1.100 reproduced
all representative bytes. One offline D rotation diagnostic at seed
1009438 differed by less than 2e−13 µdeg. All discrete results agreed.
Six new digest pairs occupy 795 B.

M1 Pro arm64 Rust 1.101 release, seven alternating warmed medians over
1,000 walks each. Fixed 126.01–128.37, E 345.57–355.23 and L
311.09–311.32 ns/tick. L spends fewer ticks computing nadir. The full L
assessment tick including preflight took 4.333–4.375 µs (128 samples per
median). Zero walk allocations, 3,416 B state, 7,632 B inclusive. Largest
inspected individual release frame 5,488 B in construction. Input and
output rows remain 309 and at most 931 B. The navigation experiment took
6.62 µs per attempted triple including draws and failure logging, excluding
summary statistics. Host measurements only.

Run the [original reproduction commands](moving_nadir.md#reproduction)
to score both grids and the paired experiment, regenerate all selectors,
time the three walks and test placement. Keep both nominal inputs in the
same directory for the cost probe.
