# Synchronous navigation queries

## Registered host study

The caller supplies signed GPS nanoseconds since noon on 2000-01-01.
`Navigator::kinematics(now)` borrows the navigator immutably and returns
J2000 r, v, a and jerk in km and seconds. Retain the committed tag's
RecordedEstimate source, Valid quality and inclusive expiry (last acceptance
plus 300 s, saturated), replacing only the sample with now. Fail without
numbers in this order.

1. NotInitialized for absent state, Invalid for terminal health.
2. Early for a request before the commit, Expired after expiry, Horizon
   beyond one minute from the commit. Compare times before taking their
   unsigned difference.
3. NumericalError for any nonfinite output.

Step first at joins. Replay from the initial prior and minute inputs or an
equivalent healthy prior retaining last acceptance. Never use future fixes,
interpolate, propagate covariance or advance from another query. Return the
committed PV bits at zero. Otherwise divide elapsed ns by 1e9 and take two
equal classical RK4 steps with the minute predictor's operation order and
stage-index weights. Evaluate the same J₂ field at the result and multiply
its gravity gradient by velocity for jerk. No caller scratch.

## Numerical and replay gates

Freeze release replay bytes before editing Rust, including the existing
exchange and a mixed acceptance, rejection, gap, expiry and refusal arc.
Require byte identity afterwards. Check shuffled and repeated queries,
interleaved steps, unchanged estimates, signed time extremes, horizon and
expiry ±1 ns, missing and terminal states and pathological finite inputs.
The 60 s query must match the predicted PV bits. Require identical vectors
on both sides of missing, gated, nonfinite, bad covariance, late and
off-grid fix joins. Accepted joins return the exact posterior. Exercise
the bench nadir evaluator with a nonzero scenario origin, both validity
endpoints and absent orbit on error, retaining the cause at the caller.

Compare five existing J₂ starts with 96-digit Taylor integration, using
endpoint coefficients two and three for acceleration and jerk. At zero J₂
use closed Kepler motion for the first fixture state and the inclined
eccentric [guidance case](../../orbital_bench/dev/guidance.md). Compare at
0, 1 ns, 1, 15, 29.5, 30, 45.25, 59 and 60 s. Check decimal fixtures on
x86-64 Linux too. Maximum Euclidean errors are 1e−5 km, 1e−8 km/s,
1e−10 km/s² and 1e−12 km/s³, allowing margin over the
[minute integration evidence](navigation_step.md#independent-checks).
Require principal frame error ≤1e−8 rad against independent nadir axes.

## Receiver experiment

Use deterministic Taylor J₂ truth from full-force row zero at every second.
Keep process tuning 1e−11 in the filter. Omit discrete truth kicks that
would introduce velocity jumps at joins. Pair 31 six-normal draws from
each exsss seed (4127, 7919, i), i = 1…1000. Initialize with truth plus
the first error and P = R. Use independent axes with σ = 5 m and 0.05 m/s,
white or stationary Gauss–Markov with 60 or 300 s time constant. For the
latter weight previous errors by ρ = exp(−60/τ) and new errors by √(1−ρ²).

Score the actual guidance evaluator every second from minute 20 through
30 including both sides of minute joins (N). Branch after minute 20 into
five missing steps (O), scoring 0…300 s inclusive and checking expiry
one ns later. Record actual acceptance ages. Compare against differentiated
[two-vector axes](https://naif.jpl.nasa.gov/pub/naif/toolkit_docs/C/cspice/twovxf_c.html)
with ω = Σ e×e′/2 and α = Σ e×e″/2. Check common-state roundoff.
Report principal angle via atan2 of skew and trace, rotation vector in
true RTN, and inertial rate and acceleration error norms. Separate
accepted correction jumps. Split δq for q = |r×v|/|r|² into first-order
position and velocity parts and a residual. Compare measured roll with
δv_N/b and (δv_N − u δr_N/|r|)/b for radial and transverse speeds u,b.
Report frame and q discrepancies over the 60 full-force pairs after 60 s
J₂ propagation. PV alone cannot bound omitted forces or true angular
acceleration.

Screen frame, rate and acceleration at 5000 µdeg, 1 µdeg/s and 0.1 µdeg/s².
These synthetic scales use a tenth of the [observation](../../orbital_bench/dev/observation.md)
tracking, noise and rounding terms. Noise and rounding are already charged.
This grants no tracking margin and says nothing about attitude knowledge.
Fail a trial on any exceedance. Allow at most two failed trials per 1000
per case. Report individual counts, pooled nearest-rank 99.73% and worst,
first failure time and seed, and age-binned rates including fresh fixes.
No confidence claim follows. Even zero failures gives a one-sided 95%
binomial upper limit of 1 − 0.05^(1/1000) ≈ 0.003. Score errors directly,
without scaling by NEES.

## Cost and decision

On M1 Pro release use at least nine warm batches with copy baseline.
Require median ≤200 ns/query for 0…59 s, reporting 0 and 60 s separately.
Require zero allocator calls, result payload ≤128 B, query frame ≤512 B,
unchanged navigator and scratch (360 and 1488 B), and ≤5% regression in
prediction and correction medians across at least three paired runs.
Include queries in the closed abort/LTO audit with no reachable panic,
≤32 KiB sections and ≤2 KiB stack.

Proceed to a separate moving-reference study only if replay, numerical,
consumer and cost gates and both white cases pass. Report correlation as
unsupported stress. A failure requires separate allocation and accuracy
evidence before reconsideration. Keep expiry and the observation unchanged.
Even a pass requires new clearance across jumps and tracking growth analysis.

## Results and decision

**Go for a separate host moving-nadir experiment with independent receiver
errors.** Both white cases passed every screen. Keep supplied references
in the baseline. Check acquisition, correction jumps, continuous clearance,
relative tracking growth and wheel margins before considering adoption.
A fix can be rejected and the requested window can outlast the estimate.
Suppress guidance then. Correlated errors remain unsupported because they
cost both accuracy and availability. This single synthetic arc establishes
no receiver envelope, distributed equivalence or target performance.

### Numerical checks

The frozen 10,423-byte minute replay matched exactly, including a mixed
arc with acceptance, late rejection, missing fixes, expiry and restart
refusal. Interleaving and shuffling queries preserved bits. Uncorrected
joins matched on all four vectors. Accepted joins used the posterior.
The [consumer test](../../orbital_bench/native/observation/tests/guidance/navigation.rs)
mapped through a nonzero GPS origin, including the endpoint. An absent
orbit gave invalid quality. The caller retained the query error.

| Reference | Rows | km | km/s | km/s² | km/s³ | Frame rad |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Taylor J₂ | 45 | 5.210e−6 | 5.208e−9 | 6.803e−12 | 3.632e−14 | 7.667e−10 |
| Kepler | 18 | 5.100e−6 | 5.057e−9 | 6.610e−12 | 3.508e−14 | 7.492e−10 |

Maxima rounded up. The decimal file regenerated byte-for-byte and the
release tests passed on x86-64 Linux. At 1,801 common states, the guidance
law and differentiated axes agreed within 4.75e−16 rad, 7.28e−19 rad/s
and 5.00e−22 rad/s². Across the 60 full-force pairs, maximum endpoint
differences were 17.493 µdeg in frame and 0.05252 µdeg/s in q.

### Receiver results

**Post-registration clarification, 28 December 2026.** The first run
stopped when white seed 79 gated at minute 20. Anchor O for every profile
and seed at its last acceptance through minute 20. Replay missing steps
from that commit, including any gated join with identical prediction bits.
Count terminal loss before the window as failure in both cases and exclude
unavailable rows from numerical distributions. No restart, resampling or
change of limits. N retains both sides of every join, including minute 20.

| Receiver | Reached window | O start at minute 20 / 19 | N / O failed trials of 1000 |
| --- | ---: | ---: | ---: |
| White | 100% | 999 / 1 | 0 / 0 |
| τ 60 s | 100% | 999 / 1 | 0 / 0 |
| τ 300 s | 99.9% | 999 / 0 | 1 / 2 |

The longer correlation lost seed 836. After acceptance at minute 12,
minutes 13–17 gated with normalized innovation squared 21.7112, 22.9956,
23.8088, 22.2707 and 23.3679. The minute 18 step expired. The sole
numerical failure was rate in O with τ 300 s. Seed 927 first crossed at
1330 s (age 130 s) with 1.000167 µdeg/s. Its peak exceeded the screen
by 1.46%. Frame and acceleration failures were zero throughout.
All scored age bins had zero exceedances including age zero, except
121–180, 181–240 and 241–300 s in that case, with 51, 60 and 60 of
59,940 samples respectively (0.085%, 0.100%, 0.100%).

Separate fixed-window counts at minutes 20–25, one sample per second.
Seed 79 shifted in white and τ 60 s. Its last 60 requests exceeded expiry.

| Receiver | Valid | Past expiry | Already terminal | Over screen among valid |
| --- | ---: | ---: | ---: | ---: |
| White | 300940 | 60 | 0 | 0 |
| τ 60 s | 300940 | 60 | 0 | 0 |
| τ 300 s | 300699 | 0 | 301 | 171 |

Pooled 99.73% / maximum, in µdeg and seconds. Each available trial gives
612 N rows and 301 O rows. Each column uses its own order statistics.

| Receiver / case | Frame | Rate | Acceleration |
| --- | ---: | ---: | ---: |
| White N | 451.20 / 575.58 | .5915 / .7190 | .001179 / .001561 |
| White O | 458.94 / 525.14 | .5719 / .6787 | .001246 / .001633 |
| 60 N | 522.88 / 677.08 | .6800 / .9059 | .001418 / .002097 |
| 60 O | 541.28 / 613.96 | .6900 / .7618 | .001611 / .002227 |
| 300 N | 532.64 / 645.20 | .7008 / .9674 | .001649 / .002296 |
| 300 O | 562.92 / 593.80 | .7275 / 1.0146 | .001870 / .002570 |

Maximum absolute rotation components and roll predictions in µdeg. The
last column compares signed roll with the measured radial component.
Maxima can occur at different ticks.

| Case | R | T | N | δv_N/b | With δr_N | Residual |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| White N | 564.85 | 122.30 | 129.91 | 564.75 | 564.85 | .00311 |
| White O | 519.99 | 239.83 | 229.95 | 519.92 | 519.99 | .00231 |
| 60 N | 670.39 | 154.03 | 153.72 | 670.35 | 670.38 | .00501 |
| 60 O | 605.84 | 271.28 | 292.77 | 605.77 | 605.83 | .00334 |
| 300 N | 626.35 | 199.12 | 221.87 | 626.28 | 626.35 | .00496 |
| 300 O | 583.31 | 321.28 | 417.32 | 583.26 | 583.31 | .00330 |

For d = |r|, position contributes N·(δr×v)/d² − 2q R·δr/d
and velocity contributes T·δv/d. Maximum magnitudes in µdeg/s follow.

| Case | δq | Position | Velocity | Residual |
| --- | ---: | ---: | ---: | ---: |
| White N | .6641 | .1485 | .6097 | 3.19e−6 |
| White O | .6768 | .3414 | .5367 | 3.72e−6 |
| 60 N | .8217 | .1959 | .7417 | 4.04e−6 |
| 60 O | .7609 | .4348 | .6047 | 5.66e−6 |
| 300 N | .9150 | .2330 | .8280 | 4.05e−6 |
| 300 O | .9647 | .4720 | .8530 | 6.98e−6 |

Largest accepted jumps in N, separate from errors against truth. Rates
and accelerations are one-sided values. They do not describe motion
through a discontinuous correction.

| Receiver | Joins | µdeg | µdeg/s | µdeg/s² |
| --- | ---: | ---: | ---: | ---: |
| White | 10992 | 625.77 | .7730 | .001615 |
| 60 | 10997 | 575.75 | .6876 | .001384 |
| 300 | 10988 | 316.50 | .4317 | .000976 |

### Host cost and reproduction

M1 Pro arm64 Darwin, Rust 1.100.0, default release. Alternate five
baseline and candidate runs. Each uses 60 prepared states, 500 walks per
batch, one warm-up and eleven retained batches. Median of run medians
and range in ns, without subtraction. Minute timings include copying.
The first gradient refactor raised prediction from 609 to 677 ns.
Keeping the original three-entry loop restored the budget.

| Path | Before | After |
| --- | ---: | ---: |
| Copy | 7.15 (7.15–7.38) | 6.78 (6.78–6.85) |
| Predict | 608.93 (608.32–615.10) | 597.21 (596.14–598.61) |
| Correct | 1399.50 (1397.05–1399.85) | 1390.25 (1387.13–1394.17) |
| Query 0–59 s | — | 131.66 (131.36–131.91) |
| Query 0 s | — | 16.74 (16.70–17.37) |
| Query 60 s | — | 133.33 (133.12–133.51) |

No allocator calls. Payload and Result each used 120 B. Navigator and
scratch stayed at 360 and 1488 B. The closed fat-LTO abort probe used
11,548 B of sections. The query wrapper used 96 B and the kernel 48 B,
144 B combined. The largest stack sum was 704 B on correction. No
undefined symbol, red-zone access or fused multiply-add remained. The
injected panic failed the link. These observations apply to this build.

From the navigation crate, use the [fixture instructions](../../../crates/orbital_estimation_navigation/dev/README.md)
and run the following with the pinned workspace toolchains.

```sh
cargo test --release --locked --offline --lib synchronous_references -- --nocapture
NAV_TIME=1 cargo test --release --locked --offline --test resources
python3 dev/audit.py
uv run --offline --no-project --python 3.12.16 python -B ../../packages/orbital_bench/dev/navigation_queries.py
```
