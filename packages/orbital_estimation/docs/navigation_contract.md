# Orbit estimate v1

This host experiment implements the [one-minute profile and equations](navigation_step.md#candidate-step).
It has no clock, scheduler, frame conversion, receiver model or access to truth.
The caller supplies centre-of-mass fixes in inertial Earth J2000 axes. Both state
and covariance axes are x, y, z (km), then vx, vy, vz (km/s). Tags are signed
64-bit GPS nanoseconds since noon 2000-01-01 GPS. Use checked differences.
Ground replay converts UTC through GPS and uses TAI for the same elapsed intervals.

`Navigator::tag()` projects the committed v1 estimate into foundation's
[version 1 tag](../../orbital_foundation/README.md#portable-estimate-tag)
on demand. The type version is independent of the estimate version.
The source is a recorded estimate. Before initialization quality is missing.
A healthy initialized, corrected or coasting state is valid, including after
a missing, malformed, mistimed, non-positive-definite or gated fix. A refused
tick leaves the tag unchanged. Numerical failure and expiry give invalid
quality until restart. The sample is the state epoch. Inclusive expiry is
last acceptance plus 300 seconds, clipped at the largest signed GPS tag
before mapping to scenario time. The caller must enforce this expiry even
when the most recent prediction is younger. Orbit supplies no pointing data.

Use gnss_minute with a correctly rounded binary64 square root provider. The host
uses f64::sqrt. Require nearest-even, gradual underflow and separate products
and sums. No powers or transcendental functions enter the step. The immutable
profile fixes two 30 s classical RK4 steps per minute, Earth J₂ about z,
a fresh identity transition and one inertial acceleration noise increment
(q = 1e−11 km²/s³). Precompute its lower factor with each axis block
a = √(qT³/3), b = qT²/(2a), c = √(qT − b²). Use Householder reductions
with positive diagonals for prediction and direct PV correction. The comparison
constructor gnss_minute_unedited bypasses only the innovation gate for experiments.

Initialize or restart explicitly from a trusted finite state and 21 finite
row-packed lower entries L with positive diagonal (P = LLᵀ). The last accepted
tag normally equals the initial tag. A vetted prior may already be 0 through
five whole minutes old. Reject other ages or overflow without replacing the
estimate. Counters start fresh. This does not restore a checkpoint.

Pass caller scratch and a consecutive tick with an optional simultaneous fix
(six values and full symmetric positive-definite 6×6 covariance). Shapes are
fixed by type. Assume zero-mean Gaussian errors independent across epochs and
of the prior. See [arrival precedence](navigation_step.md#arrival-and-validity)
for every reason. The call reports status and optional NIS. The navigator
exposes the versioned estimate, committed tag, state, L, last accepted tag,
health, last committed outcome and saturating counts. Refusals leave it
unchanged. Before initialization there is no estimate.

Prediction failure takes precedence over expiry and invalidates the old estimate
without advancing time or counters. Otherwise commit prediction before inspecting
the fix. At 300 s correction remains possible. At 360 s ignore even a good fix
and expire. Count every advanced tick once as missing without a fix, accepted
on correction or rejected otherwise, including expiry and correction failure.
Reject nonfinite fields before checking fix time, then check exact symmetry
and positive finite Cholesky pivots. Gate only for NIS > 20.06. If a finite fix overflows
the whitened squared norm, report positive infinity and reject it without
losing validity. The unedited comparison treats that overflow as a numerical
failure. Rejection preserves prediction bits. Correction arithmetic failure invalidates that
prediction. Invalid health is terminal until explicit restart. Never use an
invalid estimate for guidance.

## Synchronous queries

Call `Navigator::kinematics(now)` after processing any minute step due
at now. A successful query supplies position, velocity, acceleration
and jerk in J2000 km and seconds, with sample equal to now. It preserves
the original inclusive expiry and never advances the estimate. A request
beyond the next minute boundary requires a step even if expiry is later.
Before a correction the boundary query gives the prediction. After an
accepted correction it gives the posterior. Keep both sides distinct
when assessing clearance. See the [query contract and host study](navigation_derivatives.md)
for error precedence, replay, accuracy and limits.

See the [receiver envelope study](receiver_envelope.md) for the independent host experiment.
