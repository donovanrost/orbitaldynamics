# Gyro bias steps during tracker outages

## Registered host comparison

Can a second rate source detect a jump before it corrupts control? Keep the
[attitude study](attitude_estimation.md) conventions, simulator, MEKF, caller,
scoring, 256 seeds and streams. Only the simulator and scorer have truth.
The experiment stays in the Rust integration test. No observation change,
device selection, flight claim or production interface follows.

With unconstrained motion the same gyro readings can represent either a
bias step or a rate change. A 0.001 rad/s change in one second is within
the plant's torque authority. Returning innovations arrive too late to
prevent exposure. Multiple models need additional motion assumptions to
distinguish those histories. Diffusion large enough to cover 0.001 rad
in one second at 3.77 standard deviations needs σ ≥ 265 µrad, above
the validity ceiling of 69.4 µrad. It would lose outage bridging.

### Measurements and decision

- **M0** keeps the registered filter. Record the first ordinary innovation
  rejection and first pre-update normalized innovation squared above 40.13
  from onset. Neither changes the existing restart policy.
- **M2** uses [momentum balance](https://patents.google.com/patent/US6681182)
  with measured endpoint body rates ω and measured wheel momenta h. Let A
  contain the four wheel axes as columns and J be the diagonal inertia.
  Over each one-second interval use arithmetic means w and H of the two
  endpoint rates and projected momenta Ah. With g = w × (Jw + H), test
  r = Δω + J⁻¹(AΔh + g Δt). Use diagonal S = 2σᵣ² I +
  (2δ²/3) J⁻¹ A Aᵀ J⁻¹ for the tetrahedral array and independent uniform
  ±δ = ±0.0001 N m s feedback errors. This ignores noise in g, quadrature
  error and model mismatch. The plant has no external torque or actuator
  noise. An omitted torque d contributes about d Δt / J per axis, so
  0.00018 N m on the 10 kg m² axis is about one residual standard deviation.
- **M3** compares co-aligned units, first midpoint then endpoint. Draw the
  second constant bias, midpoint and endpoint streams from the next three
  SplitMix64 seeds after gap selection. Use the same independent Gaussian
  stand-ins (per-axis bias σ = 10 µrad/s and reading σᵣ = 20/√3 µrad/s).
  Both units share clock and packet loss. For n ≥ 1 earlier pairs subtract
  their cumulative mean difference from the current primary minus secondary
  reading before updating the mean. S = 2σᵣ²(1 + 1/n) I. Two units alone
  cannot identify the failed one (compare [three-way checks](https://ntrs.nasa.gov/api/citations/20180002043/downloads/20180002043.pdf#page=4)).
  Only the primary feeds the filter.

Alarm on rᵀ S⁻¹ r > 40.13. The three-dimensional Gaussian reference tail
is about 10⁻⁸ per test, not a guarantee for wheel errors or repeated trials.
A 0.05° drift over 12 s takes only 73 µrad/s, below the roughly 110 µrad/s
single-reading threshold scale. Differencing turns a sustained step into
an impulse for M2. No temporal accumulation test is used.

Break monitor continuity on missing, invalid or mistimed readings and reset
with the filter. On alarm publish invalid immediately, clear gyro history,
retain estimated bias and add (0.001 rad/s)² I to its covariance independent
of fault size, axis or source. Suspend testing until the first well-formed
current fix at or after alarm. Rebuild attitude there, reseed the monitor
and apply the ordinary two-fix, age and radius rules. This studies one fault.
There is no switching, averaging or correction by an inferred jump.

### Cells and acceptance

Run all 14 non-step MEKF closed cells and the M3 one-hour open ensemble.
Use the original twenty lost tracker deliveries with +0.001 rad/s on both
body x readings starting on the first lost packet. Compare reversion on
return (original), persistence through 400 s and simultaneous loss of
both gyro and tracker for the same twenty ticks without a step.

Report separately persistent 30, 100 and 300 µrad/s jumps, a persistent
1000 µrad/s jump without outage, transient secondary-only and common jumps
for M3, and M2 with J scaled by (1.05, 0.95, 1.05) on nominal and both
principal fault cells. Keep the plant unchanged. Report median, nearest-rank
p95 and maximum, first failing seed and tick, censored counts, valid radius
misses during and after the gap, caller return delivery and true pointing
peak and RMS over 120–400 s with Wilson intervals for peak ≤ 0.05°.

Require all six checks for an integration review. Compare passing candidates
on independence, sensitivity and cost. The supplied observation estimate
remains in place regardless of outcome.

1. Zero nominal alarms and zero extra inactive holds relative to active M0
   holds. Require identical nominal closed-loop outputs and trajectories
   bit for bit. Mean normalized residual square over Fresh in [2.7, 3.3].
2. Both principal faults detected on the first faulty packet in all seeds.
   Delay counts ticks from onset. Report misses separately.
3. Neither fault may yield valid packets from onset until rebuild (through
   the gap for M0 or misses), or valid knowledge error above 0.05° from
   onset through the terminal sample.
4. For both faults require p95 peak ≤ 1.10 times the matched twenty-second
   loss p95, wheel margin ≥ 0.1 N m s and zero stops or clips.
5. Valid by healthy delivery six from tracker return inclusive in every
   principal fault trial.
6. Exact same-build replay including reset. Seven warmed alternating release
   repetitions on the same host. Combined propagation, update and two-tick
   replay medians ≤ 250, 500 and 1000 ns respectively and ≤ 50 ns added
   per path. Zero allocations, ≤ 256 B added state and ≤ 1536 B total.
   Report frames against 8 KiB, full-loop times and M0 before/after spread.
