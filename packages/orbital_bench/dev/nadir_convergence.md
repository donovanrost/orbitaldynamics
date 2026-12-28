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
