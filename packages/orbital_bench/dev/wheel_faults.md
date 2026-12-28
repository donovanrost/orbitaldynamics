# Braking faults in the recorded observation

## Registered host study

Keep the [observation](observation.md) plan, fixes, one-second cadence,
inertial reference and 300/360 s shadow requests. Replace the recorder's
axial integrator with the [three-axis plant](../../orbital_attitude/docs/closed_loop.md#model-and-checks).
Only the simulator and scorer have truth. Record each run anew, including
later measurements, then replay its fixed messages. Keep the nine original
selectors as separate fixed-input controls. No guidance, estimator,
unloading, executive, device, recovery change or operational claim.

Use the original axial inputs as a control. Compare against the analytic
trajectory at every sample to 1e−12 rad and rad/s and 1e−15 N m s,
command fields to 1e−12 N m and discrete, navigation and shadow outputs
exactly. Across all runs require inertial momentum drift ≤ 1e−10 N m s,
quaternion squared norm error ≤ 1e−12, no true capacity excess and per-wheel
impulse closure ≤ 1e−15 N m s per hold. Require rejection of a simulated
stop bypass. Use eight RK4 substeps per segment and repeat representative
runs at sixteen. Report discrete changes. The
[wheel model comparison](https://hanspeterschaub.info/basilisk/_downloads/17eeb82a3f1a8e0b8617c8b8284303ed/Basilisk-REACTIONWHEELSTATEEFFECTOR-20170816.pdf#page=13)
tests blocking outward torque at the speed limit. The existing plant
also splits integration at the actual instant of each stop.

## Selection before injection

Pilot undisturbed runs only. Start at rest about (1,2,−2)/3 at 20, 30,
45 or 60 degrees. Preload X by 0.5, 0.6, 0.7 or 0.8 times capacity.
Use 64 paired seeds numbered 0–63 with separate SplitMix64 streams for
attitude, rate and wheel errors. Normalize [1, δθ/2] and right multiply
the true quaternion. Uniform component half widths are 20 microdegrees,
1e−7 rad/s and δ = 1e−4 N m s respectively. Check the 50 microdegree
knowledge bound. Keep the recorded orbit draws unchanged.

Brake onset B is the first negative achieved mean body torque dot
pre-hold rate after acceleration. P starts the hold ending at highest
absolute wheel load during the first consecutive braking episode. Use
B+3 if P is earlier. Compute both per seed on the undisturbed run.

For the margin case require every seed to avoid stops, reach 85–97% peak
load during braking, settle by 240 s and retain defer then execute.
Minimize median remaining margin. For the stress control pick the smallest
preload with a stop in every seed. Break ties by smaller angle.
Allow one documented grid extension if necessary. Freeze both before scoring.

## Matrix and scoring

Per load and seed run the control and fifteen faults.

- Miss publication at B, P or P and P+1. Keep the computed command and
  advance the caller but apply zero without starting recovery.
- Starting at B or P delay feedback by d = 1, 2 or 3 ticks for five ticks.
  Deliver nothing for d ticks then sample k−d at k. Drop the backlog and
  restore current delivery at tick five.
- Starting at B or P lose 1, 3 or 6 consecutive messages.

Keep estimates current. Check the [baseline](../../orbital_attitude/docs/capacity_recovery.md)
independently. Use the newest delivered message, inclusive two-second
freshness, immediate acquisition and two consecutive usable ticks after
interruption. Reject raw excess without clamping. Require zero commands
during suppression and recovery, explicit causes, no policy violations
and no integration errors. Exercise bad clocks, duplicate, invalid,
nonfinite, signed excess and interrupted recovery.

Count actual stops with first time and wheel, excess readings separately,
suppressed and recovering holds, causes and longest interruption.
An active hold is exposed if selected feedback differs from truth by
more than δ + 1e−15 N m s or published impulse exceeds actual headroom
by over 1e−15 N m s. Count physical false resumes only on exposed
transitions back to active. Report the first input and output differences
from paired controls by tick, field and byte, including no difference.

Settle at the earliest sample staying within 0.05° through 370 s with
at least 60 s remaining. Keep censored runs in order statistics. Report
Wilson 95% intervals for run fractions. Measure sign-independent true
attitude error at 360 s and peak and RMS over 360–370 s inclusive.
Count execute outside tolerance at the decision and anywhere in collection
separately. The [tracking replay](wheel_sensing.md#tracking-replay) now checks
knowledge and projected tracking separately. Only the scorer sees truth.
All braking cases retained their recommendations.

For consecutive current samples subtract published limited impulse from
the measured wheel momentum change. Flag magnitudes above 2δ + 1e−15 N m s.
Count detections on truncated impulses, false positives otherwise and
missing coverage. Test a gross jump and identical readings from a stopped
wheel and a biased sensor under zero torque. This residual shares the
sensor. [Fault isolation](https://backend.orbit.dtu.dk/ws/portalfiles/portal/128884088/ACA16_0095_FI.pdf#page=6)
requires evidence that separates causes.

Investigate independent wheel observation only if a margin fault run
shows a physical false resume, suppression at a true stop or active
exposure and the residual has a blind spot or misses an event. Otherwise
defer and study braking budgets. Stress alone cannot trigger this decision.
Reject reliance on the residual alone for any miss or overlap.

## Verification and budgets

Replay every run byte exactly in process. Regenerate seed zero in each
cell against committed SHA-256 digests (≤64 KiB beyond replaced axial
fixtures). Require identical bytes standalone, locally and on each of
two loopback workers, one lane and single jobs then two lanes and shuffled
pairs. Require exact outputs on Rust 1.91 and 1.100 debug and release.
Other math profiles retain the [observation tolerances](observation.md#evidence-and-limits)
and exact discrete results. Deny truth reads and check plant isolation.

Release screens are 1 µs/tick, 2 ms per replay, zero portable allocations,
16 KiB caller with scratch and messages, 60 s for the grid and 10 cases/s
per placement. For [host simulation, recording and verification](recording_latency.md),
require nearest-rank p99.9 ≤5 ms in each full grid. Disclose every call
over 5 ms with available counters and require its isolated 100-call
median ≤5 ms. This regression screen gives no deadline guarantee.
Report frames and ETF bytes.
Investigate axial increases over 15 ns/tick. Compare the existing closed
loop before and after in ABBA order, requiring no slowdown beyond spread.

## Frozen pilot selection

The undisturbed grid selected **45° with 70% positive X preload** for
margin. Peak fractions ranged from 0.955508 to 0.955615 (median 0.955565).
Every seed avoided stops, settled by 82 s and preserved both recommendations.
The next qualifying median was 0.942893 at 60° and 60%. At 30° and 80%
even the minimum exceeded 0.97. Only **60° with 80% positive X preload**
hit capacity in 64/64 trials. At 45° and 80% it was 63/64 and at 60°
and 70% it was 58/64. All other cells avoided stops. No extension.
For this geometry the X load can peak before braking. Use the registered
fallback when the within-episode maximum is too early.

## Results and decision

**Go to research independent wheel observation. Keep baseline rejection
and recovery. Do not rely on the tape residual alone.** Every margin run
with delayed or lost feedback used a cached reading outside the error
band at least once. These cached or delayed readings were the only margin trigger.
Across exposed holds the maximum absolute error was 0.013046 N m s
(rounded up) and minimum true headroom was 0.007149 N m s. Those extrema
occurred on different wheel observations. No error exceeded the headroom
of that wheel at that instant. There were no margin cuts, stops or false
resumes. Settle time ranged from 79 to 82 s versus 82 s undisturbed,
with no collection limit violation. The stress control reached
the X stop before injection in every run (2.990–10.267 s). It demonstrates
exposure during recovery, without establishing that the injected faults
caused the initial stops.

The residual detected **0 of 4,498** truncated wheel impulses with current
samples on both sides. Another 48 truncations lacked coverage. There were
no alarms on 2,994,798 intact eligible wheel intervals. In total 31,744
wheel intervals lacked coverage. This confirms a structural limit. Orient the wheel coordinate outward
toward the stop. With consecutive current measurements, let n and n′
be the two signed errors. The limiter bounds published impulse by
capacity minus measured momentum. Under ideal actuation, any truncated
amount c therefore satisfies 0 ≤ c ≤ −n ≤ δ. The residual n′ − n − c
lies between n′ and n′ − n, so its magnitude cannot exceed 2δ. Without
truncation the same bound follows by subtraction. Other torque losses
could breach the bound and were not simulated.

The measured headroom can limit the
command even when true headroom is zero. If a wheel at capacity reads
low by ε and commands ε outward, a subsequent exact reading gives zero
residual despite rejection of the entire impulse by the plant. Constant
bias can also cancel. The gross jump control did raise an alarm.

The [follow-up comparison](wheel_sensing.md#results-and-decision) tests independent sensing.
A second rotor speed sensor could tighten the headroom estimate.
Drive current or an at-limit indication could reveal loss of delivered torque. Compare missed stops, false alarms and detection
delay under bias, dropout, common clock faults and torque loss, including
the previously masked band. Require sourced sensor error and timing
limits before considering a policy change. Body response alone cannot
resolve the two aligned Z wheels. Keep the duplicated feedback rules
under the same transition tests pending a separate executive review.

All 2,048 loaded recordings replayed exactly, with no gate violation or
integration error. Peak inertial momentum drift was 3.81e−12 N m s or less.
Doubling the substeps preserved modes, feedback diagnostics, clips,
shadow outcomes and settle times on all representatives. No run was
censored. All recommended execution at 360 s. None exceeded 0.05° at
that sample or anywhere in collection. This small final error does not
bound the transient or establish safe execution under other conditions.

### Reading the results

Each row covers 64 seeds. B and P are the two anchors. The numeral counts
holds of loss or miss, or seconds of delay. Table entries give

- **Stops** as runs with a stop / stop entries / delivered excess messages.
- **Interruptions** as suppressed holds / recovering holds / longest combined stretch.
- **Causes** as bad / stale / suppressed at a true stop. Causes can overlap.
- **Exposure** as runs exposed / holds exposed / runs with false resumes / false resumes.
- **Settle** as nearest-rank median / 95th percentile / maximum in seconds.
- **Pointing** as worst decision / collection peak / worst run RMS in microdegrees.
- **Residual** as eligible cuts / detections / missing wheel intervals / missing cuts.

Per-cell Wilson 95% intervals for run counts 0, 54, 55 and 64 are
0–5.67%, 73.57–91.29%, 75.38–92.43% and 94.33–100% respectively.
Paired seeds recur across cells. Intervals do not describe a fleet.

| Case | Stops | Interruptions | Causes | Exposure | Settle | Pointing | Residual |
| --- | --- | --- | --- | --- | --- | --- | --- |
| margin-control | 0/0/0 | 0/0/0 | 0/0/0 | 0/0/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/0/0 |
| margin-missB | 0/0/0 | 0/0/0 | 0/0/0 | 0/0/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/0/0 |
| margin-missP | 0/0/0 | 0/0/0 | 0/0/0 | 0/0/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/0/0 |
| margin-miss2P | 0/0/0 | 0/0/0 | 0/0/0 | 0/0/0/0 | 81/81/81 | 32.40/37.10/32.25 | 0/0/0/0 |
| margin-delay1B | 0/0/0 | 0/0/0 | 0/0/0 | 64/320/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-delay2B | 0/0/0 | 0/0/0 | 0/0/0 | 64/320/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-delay3B | 0/0/0 | 192/64/4 | 0/192/0 | 64/128/0/0 | 81/81/81 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-loss1B | 0/0/0 | 0/0/0 | 0/0/0 | 64/64/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/512/0 |
| margin-loss3B | 0/0/0 | 64/64/2 | 0/64/0 | 64/128/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/1024/0 |
| margin-loss6B | 0/0/0 | 256/64/5 | 0/256/0 | 64/128/0/0 | 80/80/80 | 32.40/37.10/32.25 | 0/0/1792/0 |
| margin-delay1P | 0/0/0 | 0/0/0 | 0/0/0 | 64/320/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-delay2P | 0/0/0 | 0/0/0 | 0/0/0 | 64/320/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-delay3P | 0/0/0 | 192/64/4 | 0/192/0 | 64/128/0/0 | 80/80/80 | 32.40/37.10/32.25 | 0/0/1536/0 |
| margin-loss1P | 0/0/0 | 0/0/0 | 0/0/0 | 64/64/0/0 | 82/82/82 | 32.40/37.10/32.25 | 0/0/512/0 |
| margin-loss3P | 0/0/0 | 64/64/2 | 0/64/0 | 64/128/0/0 | 81/81/81 | 32.40/37.10/32.25 | 0/0/1024/0 |
| margin-loss6P | 0/0/0 | 256/64/5 | 0/256/0 | 64/128/0/0 | 79/79/79 | 32.40/37.10/32.25 | 0/0/1792/0 |
| stop-control | 64/64/582 | 582/303/27 | 582/0/566 | 64/284/55/91 | 91/106/121 | 32.44/37.18/32.27 | 284/0/0/0 |
| stop-missB | 64/64/702 | 702/355/27 | 702/0/686 | 64/280/54/89 | 93/123/140 | 32.44/37.18/32.27 | 280/0/0/0 |
| stop-missP | 64/64/582 | 582/303/27 | 582/0/566 | 64/284/55/91 | 92/107/122 | 32.44/37.18/32.27 | 284/0/0/0 |
| stop-miss2P | 64/64/582 | 582/303/27 | 582/0/566 | 64/284/55/91 | 92/109/124 | 32.44/37.18/32.27 | 284/0/0/0 |
| stop-delay1B | 64/64/572 | 572/300/27 | 572/0/553 | 64/544/55/91 | 91/106/121 | 32.44/37.18/32.27 | 277/0/1536/8 |
| stop-delay2B | 64/64/570 | 570/299/27 | 570/0/552 | 64/547/55/91 | 91/106/121 | 32.44/37.18/32.27 | 277/0/1536/9 |
| stop-delay3B | 64/64/569 | 758/360/27 | 569/192/553 | 64/361/55/91 | 93/113/127 | 32.44/37.18/32.27 | 277/0/1536/8 |
| stop-loss1B | 64/64/582 | 582/303/27 | 582/0/566 | 64/297/55/91 | 91/106/121 | 32.44/37.18/32.27 | 277/0/512/7 |
| stop-loss3B | 64/64/568 | 632/360/27 | 568/64/552 | 64/361/55/91 | 92/109/124 | 32.44/37.18/32.27 | 277/0/1024/8 |
| stop-loss6B | 64/64/570 | 826/363/27 | 570/256/556 | 64/361/55/91 | 95/114/128 | 32.44/37.18/32.27 | 277/0/1792/8 |
| stop-delay1P | 64/64/575 | 577/301/27 | 577/0/560 | 64/591/55/91 | 91/106/121 | 32.44/37.18/32.27 | 284/0/1536/0 |
| stop-delay2P | 64/64/575 | 579/301/27 | 579/0/562 | 64/590/55/91 | 91/106/121 | 32.44/37.18/32.27 | 284/0/1536/0 |
| stop-delay3P | 64/64/575 | 768/361/27 | 581/192/566 | 64/407/55/91 | 92/112/126 | 32.44/37.18/32.27 | 284/0/1536/0 |
| stop-loss1P | 64/64/573 | 575/301/27 | 575/0/559 | 64/345/55/91 | 91/106/121 | 32.44/37.18/32.27 | 284/0/512/0 |
| stop-loss3P | 64/64/574 | 642/363/27 | 580/64/564 | 64/407/55/91 | 91/109/124 | 32.44/37.18/32.27 | 284/0/1024/0 |
| stop-loss6P | 64/64/574 | 834/362/27 | 586/256/570 | 64/407/55/91 | 94/114/127 | 32.44/37.18/32.27 | 284/0/1792/0 |

### First differences and reproduction

For seed zero B/P are 11/14 s on margin and 25/28 s on stress.
Every fault first differs at its named anchor. Each miss changes byte
zero of the input miss flag and byte three of output delivery, keeping
the attempted command. Every loss and delay changes byte zero of wheel
input and byte zero of body torque. Both controls have no difference.
Offsets are zero-based within fields. The seed-zero stress stop occurs
on X at 3.353442 s in every cell. The recorder prints the first stop
and both first differences separately for every seed. Replay versus
each recording has no difference.

From the root, use a fresh temporary directory. Without WHEEL_GRID the
recorder now emits the 32 original representatives and additional
[wheel sensing cells](wheel_sensing.md), each at two precisions. The row header gives field
order. The final three values are maximum absolute wheel error, minimum
headroom (infinite without exposure) and count of same-wheel errors
above headroom, all restricted to exposed holds. Settle values greater than 310 indicate right censoring. Times
for execution are host measurements, excluded from replay bytes.

```sh
cargo run --release --locked --offline --bin observation_record -- pilot
dir=$(mktemp -d)
WHEEL_GRID=1 cargo run --release --locked --offline --bin observation_record -- "$dir"
OBSERVATION_TIME=1 tools/test --jobs 1 --only-changed orbital_bench -- --include integration test/observation_replay_test.exs
```

The [recorder](../native/observation/src/record.rs) writes input and
expected output separately. The [placement test](../test/observation_replay_test.exs)
regenerates both against [digests](../native/observation/fixtures/wheels.sha256).
Only the input goes to the replay process. Each job carries one recording
and the expected bytes for comparison by the BEAM adapter. The harness
also checks deterministic ETF digests. All representatives and original
selectors matched standalone on Rust 1.91.0 and 1.100.0 debug and release.
Every representative matched locally and on both peers on one host.
The replay executable had no plant symbols and replayed the axial control
in both file and Port modes with network and truth-file reads denied.

### Cost on one arm64 host

Default optimized build, Rust 1.101.0, Apple M1 Pro. The complete grid
including in-process replay and representative refinement took 1.00 s.
Median recording with verification was 417 µs, maximum 1.43 ms.
In ABBA comparisons the existing noisy acquisition benchmark measured
450.84–451.12 ns/sample before extraction and 443.12–443.91 after.
The noisy day measured 457.21–457.38 before and 448.51–450.18 after.
Reading geometry directly avoided copying arrays into each hold.

Axial median of five batch medians rose from 127.13 to 132.19 ns/tick.
An intermediate version took 147.68 ns. Pairing selected time and age
and borrowing cached feedback together removed redundant selection work.
Decode through encode took 61.50 µs. The portable walk allocated nothing.
State was 2,240 B and total caller storage with messages and scratch
6,792 B. Rust 1.100 arm64 prologues reserved 2,336 B in step and 6,784 B
in host replay, excluding nested frames. No target inference follows.

Four replicas per recording, 128 total per placement. Rates divide by
summed dispatch wall time including handshake. ETF sizes are per four
replicas, excluding distribution framing.

| Placement, lanes × chunk | Cases/s | Job / output bytes |
| --- | ---: | ---: |
| Local 1 × 1 | 274 | 562260 / 214452 |
| Local 2 × 2 shuffled | 531 | 281132 / 214452 |
| Two peers 1 × 1 | 376 | 562340 / 214452 |
| Two peers 2 × 2 shuffled | 431 | 281172 / 214452 |
