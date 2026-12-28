# Independent wheel indications in the recorded observation

## Registered comparison

Can an independent rotor measurement or drive indication expose the cuts
missed by the [shared residual](wheel_faults.md#results-and-decision)?
Decide whether to review a recovery policy. Keep the existing limiter,
feedback gate and recovery. No unloading, executive, hardware or operational
claim. Only the simulator and scorer see truth. Regenerate the closed loop
after each injection, then replay its recorded messages. Keep the nine
fixed-input selectors separate.

### Measurements and alarms

All numbers below are synthetic assumptions. The [rotor torque balance,
equations 1–2](https://arxiv.org/pdf/2509.04060) motivates observing speed
and motor current separately. Assume exact conversions to momentum and
torque. [Flight telemetry](https://ntrs.nasa.gov/citations/20090040058)
includes rate and drag samples four and eight seconds apart respectively.
Our instantaneous synchronous one-second endpoints assume much more.
Keep the [plant's hard speed limit](wheel_faults.md#registered-host-study).

Use independent bounded uniform errors per wheel and tick. Keep primary
A at δ = 0.0001 N m s. Give rotor B its own sample and arrival stamps,
validity and stream. Like precision uses δB = δ and current error ε =
0.0002 N m (1% rated). Precise divides both by ten. Scale the same
normalized SplitMix64 draws in both recordings. Header selects precision.
Current and limit travel with A, sharing its clock and packet losses.
Use valid finite current samples only, including raw excess readings
rejected by control. A gap breaks a difference pair.

At tick k compare the published wheel impulse u over the preceding second
(zero for missed publication) to these measurements. Add 1e−15 N m s to
each numerical threshold. Report separate coverage and alarm masks.

| Test | Alarm | Assigned roles |
| --- | --- | --- |
| R0 | Absolute change in A minus u, taken in magnitude, exceeds 2δ | Stop, loss |
| R1b | Magnitude of B change minus u exceeds 2δB | Stop, loss |
| R1x | Simultaneous absolute A−B difference exceeds δ+δB | Bias only |
| D1 | Absolute difference of current-derived impulse and u exceeds ε × 1 s | Stop, loss |
| D2 | Drive reports outward inhibition during the hold | Stop only |

Integrate motor demand over unblocked segment durations. Latch D2 from
a segment blocking nonzero post-gain demand. Assume an exact drive bit
except where explicitly faulted. This assumption bounds any conclusion.
Freeze one combination per precision using D2 for stops, R1b for loss
and R1x for bias. No voting or feedback to control.

With current A and ideal actuation, measured headroom bounds the outward
cut c by δ plus absolute bias. B sees e′−e−c. For independent uniform
errors the difference has triangular density (2δB−|x|)/(4δB²) on
[−2δB,2δB]. Integrating its lower tail to c−2δB gives c²/(8δB²)
through 2δB, then 1−(4δB−c)²/(8δB²) through 4δB. Current sees eI−c,
giving min(1,c/(2ε)) in one-second units. Ignoring roundoff, guaranteed
detection requires c above 4δB or 2ε respectively. Endpoint errors
can also hide loss above 2δ. A constant bias cancels in differences
after onset. A cross-check contains both noises and cannot identify
the faulty unit.

### Paired runs

Repeat all [braking cells](wheel_faults.md#matrix-and-scoring) at both
precisions, seeds 0–63. On the undisturbed 45°/70% margin run find the
hold immediately before the first sample reaching 90% capacity on any
wheel. Require that anchor and no stops in every control. Match prefixes
up to the intervention. Add the following margin trials starting there.

- Impart +X body momentum m × 0.2 × (1−0.955565) N m s at the boundary,
  adding impulse divided by inertia to rate and rotating the impulse into
  the inertial conservation reference. Use m = 0.5, 1.5, 3. Before scoring
  require causal cuts on all 64 high runs or extend once to 6. Report
  both smaller counts.
- Persistently scale X torque by 0.9, 0.5 or 0. Drive loss scales current
  too. Rotor loss opposes commanded torque while current follows motor
  demand. This gain proxy omits friction physics.
- Add persistent X bias to A of ±0.5δ, ±δ or ±5δ. Repeat ±0.5δ with
  the high kick. Count readings and alarms within the [masked band](../../orbital_attitude/docs/capacity_recovery.md)
  above capacity through capacity + δ. Never clamp.
- Bias B by +5δ on X. Separately drop six B packets, advance both sample
  stamps one tick for five ticks, or hold the X limit bit off, each with
  the high kick. Hold it on without a kick as a negative control.
- Scale wheel and current errors by 1.25 with and without the high kick.

### Scoring and decision

Preserve the prior physics, refinement, delivery, exposure, pointing and
first-difference checks. Separate physical entries (time from post-gain
demand), exact contacts and cuts beyond headroom by over 1e−15 N m s.
Zero gain cannot cut. Count consecutive cut holds per wheel as one episode.
Credit only same-wheel alarms on its first two cut holds, delay one or
two ticks from hold start. Count uncovered episodes as misses and report
covered results too. Report individual cuts, non-cut alarms during faults,
clean eligible alarms, Wilson 95% intervals and joint signatures. Report
nearest-rank median, p95 and maximum including misses as infinity.
Time bias from first affected sample and loss from first nonzero affected
hold. Count loss opportunities only on nonzero holds.

Require all applicable screens for a review. A single stop detector must
also pass its assigned loss test. Bias-only and stop-only diagnostics
cannot qualify alone. Combinations must pass both fault roles.

1. Zero clean alarms on eligible in-spec intervals without cuts or active
   faults. Report widened-error rates separately.
2. Every episode within two ticks on stress control and healthy-indication
   kicks m ≥ 1.5 including primary bias. Report delivery faults, bad clocks,
   B faults, stuck flags and widened errors separately.
3. Both ±δ biases detected in every seed within 30 samples, and every
   drive and rotor loss in every seed within five nonzero holds.
4. Keep the [host screens](wheel_faults.md#verification-and-budgets).
   Require ≤40 ns/tick added median and ≤256 B added state. Compare
   axial and loaded walks in seven warmed ABBA repetitions. Report spread,
   frames, allocations, storage, recording, grid, placement and ETF costs.

Require exact in-process replay throughout, original scientific bytes
against all prior representative digests after removing extensions, and
seed zero per cell and precision standalone, local and on two workers.
Keep both placement schedules, Rust 1.91 and 1.100 debug and release,
x86-64 Linux fixture regeneration and the prior cross-profile tolerances.

### Frozen approach pilot

Every undisturbed seed avoided stops and gave the same anchor at 4 s.
At m = 0.5, 1.5 and 3, respectively 0, 57 and 62 of 64 runs cut.
The registered extension to **m = 6** gave 64/64. Keep all four levels
and use 6 for the paired high-kick cells.
