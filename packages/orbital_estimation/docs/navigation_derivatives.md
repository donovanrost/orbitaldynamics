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
