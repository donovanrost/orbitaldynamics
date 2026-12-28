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

## Results and decision

**Go for a host integration review of M3. No-go for adopting either check
in the observation.** Both passed the six registered checks. M3 caught more
small steps with lower measured overhead and does not need accurate inertia
or wheel telemetry. Its extra sensor is hypothetical. A common jump defeated
it, and a secondary-only fault suppressed a healthy primary. Neither monitor
kept pointing within 0.05° through the twenty-second outage. Keep the
supplied estimate and the [observation limits](attitude_estimation.md#results-and-decision).

Detection reduced the reverting p95 peak from 1.493° to 0.0846° and
the persistent peak from 11.60° without recovery to 0.0845° with recovery.
The matched loss shows why the remaining error matters. The spacecraft
coasts for twenty seconds before fixes resume. To maintain pointing, test
whether an independently trusted rate source can support valid propagation
during the outage.

### Detection, exposure and recovery

Across 3,584 nominal trajectories per monitor there were zero alarms,
zero additional inactive holds and zero differing traces. The comparison
covers the filter state and diagnostics, plant, caller inputs and outputs.
Mean normalized squared residuals were 3.0073 for M2 and 3.0035 for M3.
M3 also produced zero alarms over 256 one-hour open runs. These repeated
seeds and shared prefixes are paired evidence, not independent tail tests.

In each principal cell both monitors alarmed on packet zero relative to
onset in 256/256 trials. Neither released a valid estimate in the outage
or had a valid knowledge error over 0.05° from onset to 400 s. Each had
116 radius misses after return and none in the outage. All recovered
validity on delivery two and control on three.

M0 crossed both innovation thresholds 20 s after onset in every trial.
Each cell had 3,072 valid gap samples outside both the radius and 0.05°.
With reversion, M0 recovered on deliveries four and five respectively
and missed the radius another 116 times. With persistence, the narrow
restart bias prior led to repeated rejection. All 256 returns for both
validity and control were censored at 400 s.

### Matched pointing

True pointing in degrees over 120–400 s, median / p95 / maximum. M2
and M3 gave the same results in each principal cell.

| Case | Peak | RMS |
| --- | --- | --- |
| Twenty lost, both sensors | .07060 / .08423 / .08907 | .01441 / .01731 / .01824 |
| Reverting, M0 | 1.48399 / 1.49337 / 1.50429 | .32916 / .33102 / .33302 |
| Reverting, M2 and M3 | .07077 / .08455 / .08968 | .01456 / .01740 / .01872 |
| Persistent, M0 | 10.70882 / 11.60261 / 11.84586 | 5.83165 / 7.00844 / 7.20072 |
| Persistent, M2 and M3 | .07074 / .08454 / .08967 | .01456 / .01740 / .01871 |

The p95 ceiling from matched loss was 0.09265°. Every row had 0/256
within 0.05° (95% Wilson 0–1.48%). Minimum margin was 0.13411 N m s
rounded down, with no stops or clips. On seed 0x510e527fade682d1 the
fault started at 226 s. M0 passed 0.05° at 229 s, both monitors and
matched loss at 243 s. Coasting alone sufficed to miss the limit.

### Sensitivity and failure cases

- At 30 µrad/s both missed every jump. The p95 peak was .05089° and
  242/256 passed. At 100 µrad/s M2 alarmed at onset 60 times, missed
  196 and had p95 .15221°. M3 caught 189 at onset and all within four
  ticks (p95 delay two). It exposed 102 valid gap samples, 58 outside
  the radius. Its p95 peak was .08676°. At 300 µrad/s both caught all
  on the first packet and p95 was .08455°. M0 had one clip and 87
  censored control returns at that magnitude.
- With continuous fixes M0 gated the persistent 1000 µrad/s jump at
  onset yet never recovered. Both monitors detected immediately, returned
  on deliveries two and three and held all peaks within .05° (p95 .01387°).
- M3 missed every common transient, reproducing M0. It detected all 256
  secondary transients at onset with the same pointing cost as primary
  transients. Independent fault isolation would need more evidence.
- The perturbed inertia produced 138 nominal alarms and 582 additional
  inactive holds across the repeated cells. The first Fresh alarm came
  at 2 s on seed 1985636546581397400. Both principal steps were still
  detected at onset, with eight extra alarms in each cell.

### Deviation and delayed recovery

The registered current-fix rule originally required sample time equal
to delivery tick. In the inertia stress that stranded all 58 alarmed runs
with delayed trackers and raised total extra inactive holds to 23,164.
The revised rule admits samples taken at or after the alarm, subject to
the existing latency checks. Clearing the snapshot ring excludes earlier
samples. The filter rebuilds at sample time and replays newer increments.
All affected delayed runs resumed control, 16/16 with one tick of delay
and 13/13 with two, both with and without the ten-second gap. Before and
after the change, all nominal and principal traces matched bit for bit
for M0, M2 and M3. Stress runs are outside that comparison.

Two additional diagnostics delay tracker packets by 1.5 s (two delivery
ticks) while retaining the twenty lost deliveries. Both monitors detected
all jumps immediately. With reversion, valid return delivery was 6 / 6 / 7
and control 7 / 7 / 8 (median / p95 / maximum). With persistence every
run returned on deliveries six and seven respectively. No returns were
censored. Peak p95 was 0.11397° and 0.11387° respectively. Delayed samples
can span the reversion, so a single constant bias no longer describes
the replay interval. These post-registration diagnostics do not extend
the six-delivery acceptance result to delayed faults.

### Cost and reproduction

Rust 1.101.0 on an M1 Pro, default release. Each entry gives the median
and range in ns per packet over seven alternating warmed runs of 200,000.

| Path | Propagation | Current fix | Two-tick replay |
| --- | --- | --- | --- |
| Original M0 | 163.37 (162.58–163.91) | 424.50 (422.86–425.29) | 587.02 (586.53–589.99) |
| M0 | 152.34 (151.47–154.61) | 404.82 (403.41–407.53) | 584.82 (583.75–586.43) |
| M2 | 181.76 (181.58–182.07) | 439.99 (438.84–440.44) | 618.65 (617.60–619.74) |
| M3 | 180.80 (180.30–181.07) | 432.13 (431.53–433.50) | 612.46 (612.00–615.72) |

An intermediate unmonitored replay took 604–608 ns. Writing predictions
directly into disjoint adjacent slots removed that regression and reduced
the filter tick frame from 1,280 to 896 B. The equations and registered
outputs were unchanged. Maximum added median cost was 35.17 ns for M2
and 28.46 ns for M3. The allocation probe counted zero calls. Either
monitor adds 256 B to 1,168 B. Release arm64 prologues inspected with
`otool -tvV` reserved 256 B for the wrapper, 448 for observation, 144
for fault reset, 784 for prediction and 1,504 for update. These individual
frames do not establish target stack usage.

Full Fresh simulation without scoring took 688.81 ns/tick for reuse,
1,102.75 for M0, 1,127.52 for M2 and 1,255.13 for M3 including synthesis
of the extra unit. Original reuse and M0 took 685.18 and 1,112.55.
Mixed direct, active and suppressed caller medians were 119.32, 141.86
and 30.99 ns after the study.

Run from the repository root. The [scorer](../../../crates/orbital_attitude_control/tests/closed_loop/sim/determination/faults.rs)
prints each cell, first failures, and timing ranks with infinity for
censored observations followed by their count. Loop times are in reuse,
M0, M2, M3 order. The [wheel check](../../../crates/orbital_attitude_control/tests/closed_loop/estimator/monitor.rs)
and [paired check](../../../crates/orbital_attitude_control/src/estimator/monitor.rs) consume timestamped measurements only.

```sh
cargo test --locked --offline --test closed_loop --test allocation
cargo test --locked --offline --release --test closed_loop determination -- --ignored --nocapture --test-threads 1
cargo test --locked --offline --release --test closed_loop sim::bench::timing -- --ignored --nocapture
```
