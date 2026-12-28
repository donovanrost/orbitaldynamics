# Matched estimation and tracking on the identity hold

## Registration before scoring

Use the [recorded sensor experiment](estimator_observation.md) and its
registration, including the 5I plant, Hamilton convention, timing, hard
validity checks, control and shadow-only authority. Only synthesis and
independent evaluation see truth. No orbit-derived attitude, isolation,
controller change or adoption. Compare both tracking calculations on one
history per sensor design, seed and monitor setting.

The consumer needs true principal attitude error strictly below 50,000 µdeg
throughout the ten-second collection. Retain the experimental 15,000 µdeg
knowledge grant (30% of the ceiling), leaving at least 35,000 for estimated
separation and motion at the grant limit. Keep the supplied baseline separate.
Test whether reducing the dominant roll terms suffices and then whether
reducing rate noise buys enough motion headroom.

### Frozen inputs

| Design | Tracker cross/roll temporal σ, alignment, spatial (arcsec) | ARW °/√h, instability °/h, walk (°/h)/√h |
|---|---|---|
| R | 5.8/38.4, 3.48/23.04, 2.61/17.28 | .0397, .3, .3 |
| S | 1.2/.8, .72/.48, .54/.36 | .0397, .3, .3 |
| L | same as S | .005, .03, .03 |

Use paired entries in the [survey](https://www.nasa.gov/smallsat-institute/sst-soa/guidance-navigation-and-control/),
table 5-5 (1.5/1 arcsec) and table 5-9 (first variant of the 0.42 kg
single-axis gyro, three simulated axes). Mixed confidence conventions
do not establish hardware performance. Keep the synthetic 80/48/36%
partition of total accuracy, with independent temporal draws and fixed
alignment and field errors per run. Treat spatial error as bias on this
hold per [sensor error terminology](https://ecss.nl/wp-content/uploads/standards/ecss-e/ECSS-E-ST-60-20C31July2008.pdf)
§5.5.2.2. R and S inherit a synthetic gyro stress. Walk changes bias by
one instability scale in an hour RMS. Keep 100 ppm scale, 1 µrad/s
quantization, .05 rad/s saturation and 1 ms gyro lag. Tracker period 1 s,
delay .3 s, omit samples 360–361 so deliveries 361–362 are actually lost.

R retains original tuning and allowances. For S and L use diagonal
temporal variances and nominal ARW, even under mismatch. For both filter
and forecast use effective one-second bias walk
u = √((walk/60)² + 2 instability²/100) in °/h, converting to µdeg/s.
The second variance bounds the one-step stationary increment variance
2σ²(1−exp(−1/100)) of the simulated colored bias. Diffusion neglects
mean reversion. Keep the linear colored allowance too. M3 uses the
design's white noise, suppresses on alarm and never selects a unit.
Keep 12 s age, two fixes, innovation gate and 15,000 radius cutoff.

### Knowledge and motion

All comparison quantities below use µdeg and seconds. Use the prior
3.77 covariance radii (three-axis, pointwise only, no joint probability).
For S/L, k is current angle radius plus B = 2172/1889. Add the norm
of (1.26,1.26,.84) arcsec, .01 rad/s × 1 ms and one second of U,
rounding the sum up. U charges .01 rad/s × 100 ppm, √3 half steps,
3.77 times instability and .011 rad/s² × 1 ms as in the original
acquisition model. Round U up to 1052/769 for prediction. Keep k even
when settled. The estimate is valid only now. Use the prior conditional
D(j) and rate radius Rv with these noise terms. D expires at the next fix
or discontinuity. At hold j use K = max(D(j), 15000+B) for later valid
fixes. Rv is a statistical assumption through the window, including
after corrections. Check it independently.

T0 uses the [original recurrence](observation.md#tracking-evidence).
T1 starts at the same X = e+k and W = measured speed + Rv, V = W.
For zero total momentum and no disturbance the gyroscopic term vanishes.
The sum of measured wheel momenta projected on body axes is −5v plus
feedback error. For true body rate v, rate error δ, fraction h of a hold
and diagonal mean gain G in [0,1] (average the two Z gains), rate becomes

    (I − .16hG)v + hG[pose − .16δ − δ×v + (v+δ)×feedback_error/5].

Limits, loss, stops and suppression can attenuate independently. The
first term has norm at most V. Bound pose by .01(X+K) via 2 sin(θ/2) ≤ θ.
Allow 3 µdeg/s for projected feedback error divided by five, covering
two opposite 1e−7 N m s biases even without cancellation. Use a lower
bound on µdeg/radian in denominators. Ceil each term separately.

    A_j = .01(X+K) + .16 Rv + Rv V / 57295779 + 3(V+Rv) / 57295779 + 1
    X' = X + V + ceil(A_j/2)
    V' = V + A_j

Monotonicity gives speed ≤ W + A₉ t throughout, so retain the exact
shadow test E = e+k+10W+50A₉ < 50000. Arithmetic overflow gives unknown.
The extra unit is for roundoff. Neither calculation reads future inputs.

For S/L try U = 432/149 for Rv and D only, charging lag at 10000 µdeg/s².
Require previous absolute limited wheel torque sum divided by five ≤ 10000
in angular units. Require T1 W ≤ 5000, Rv ≤ W, W+10A₉ ≤ 10000,
final X ≤ 50000 and all K ≤ 50000. Under these hypotheses absolute
command acceleration is bounded by .01(50000+50000)+.26(10000+5000)+1
= 4901, so the next delayed sample remains inside the assumed domain by
induction. A speed growth bound alone would not imply this. Otherwise
recompute with acquisition U. Use identical forecasts for T0 and T1.

### Analytic expectations

Use the [scalar prediction](estimator_observation.md#what-blocked-execution)
with 357 updates then one prediction, e = 2000 and measured speed 1.6
times white σ rounded up. Roll radii S/L 2645/576, cross 2774/690,
white floors 2494/314. Cross dominates. S falls back to acquisition U.
L should pass T1 at this point, with fallback E = 51899 if unsettled.

| Design | k | Rv | W | T0 A | T0 E | T1 A | T1 E |
|---|---:|---:|---:|---:|---:|---:|---:|
| S | 4946 | 3889 | 4948 | 25738 | 1343326 | 1816 | 147226 |
| L | 2579 | 503 | 637 | 5066 | 264249 | 491 | 35499 |

### Screens and cost

Run seeds 0–255 in both monitoring arms. Inherit the [stress grid and
gates](estimator_observation.md#scoring-and-decision), including corners,
all ten step cases and adjacent brackets without interpolation. Replace
duplicate low points with the old nominal, include walk 0/.03/.3/3 for L.
Rerun the original grid separately. Add fresh loss 361–370, delayed loss
360–369, independent wheel gains (0,.5,1,.25) and all zero from 360 to
370, and filter and monitor reset just before tick 300 with pending fix
rejected. Preserve plant and orbit. Check total momentum drift ≤ 1e−10
N m s, feedback cancellation and gains. Report initial acquisition,
reset, return, alarms, false suppression, valid fault exposure, errors and
conditional drift separately. Compare valid holds to K and Rv. Report
sampled maxima of speed/W, speed/(W+At) and angle/E separately from
continuous eight-substep checks with depth-12 bisection in both windows.

Require two-sided 95% Wilson lower ≥ .95 for nominal APE, coverage,
knowledge and tracking admission and execution among independently
eligible runs. Empty or universal deferral fails. Pooled valid AKE
miss fraction ≤ .003 against both k and grant. Require comparable
nominal and dropout drift with zero misses. Report fault drift separately.
Require zero continuous angle or speed misses, unresolved intervals,
hard validity failures or permissive differences across stresses and
faults. Preserve failed seeds. A matched paired design must pass all
screens for review. Passing changes no authority.

Exact replay every run. Compare the original report at seven decimals
and exact discrete counts. Require identical representative bytes and
discrete results on Linux x86-64, ratios within one part per million
absolute. Replay S/L seed zero nominal, late primary onset and reset,
both monitor settings, standalone, locally and on two loopback workers.
Keep only hashes. Inherit the original seven alternating warmed release
budgets including filter 250/500/1000 ns, pairing +50 ns, walk baseline
+1000 ns/tick, zero allocations, 1536 B state, 16 KiB inclusive, 8 KiB
individual frames and 512/2048 B rows. T1 evidence ≤ 2 µs, ≤ 1 KiB frame,
no tables. Report assessment peaks and linked stack beside the moving
consumer's 6384 B and 8 KiB whole-step screen for information only.
