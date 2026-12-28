# Acquisition with noisy wheel momentum feedback

## Study design

Use the [closed-loop host plant](closed_loop.md#model-and-checks) and
unchanged controller. The baseline rejects any excess momentum reading,
coasts on zero torque and needs two usable samples to resume after an
interruption. Keep two-second freshness, four integration steps per segment,
true stops at ±0.2 N m s and a reference rotating at 0.001 rad/s about
(2, −1, 2)/3. Keep raw messages on tape. Neither caller sees plant truth.

Compare a test-only adapter V1. On a copy of delivered feedback, replace
cap < |h| ≤ cap + δ with signed capacity before validation. Fix δ at
0.0001 N m s for every cell. This masks a band 0.05% of capacity wide,
including indistinguishable faults. Merely accepting raw excess would
also shift the controller's allowable torque interval. Preserve all other
checks, including excess beyond the band.

Pair 256 seeds in each cell, starting at 0x510e527fade682d1 followed by
successive SplitMix64 outputs from that state. Keep separate streams for
estimate, wheel, direction and Gaussian draws. Run 600 one-second holds
and a terminal observation. Recovery time is the earliest sample from
which true angular error stays ≤ 0.05° through the endpoint. Require at
least 60 s of remaining observation. Right-censor later starts at 540 s.
Report Wilson 95% intervals for recovery and the [outage study](outage_prediction.md)
order statistics including the censored tail. Also report true peak and
RMS over 120–300 s.

- Cross 15° through 90° by 5°, plus 120° and 170°, with independent uniform
  wheel noise of half-width 0, δ/4, δ and 4δ. Use axis (1, 2, −2)/3,
  tetrahedral wheels, initial momenta (0.01, −0.02, 0.03, −0.04) N m s,
  no extra plant rating cap and nominal attitude and rate noise.
- At 20°, 35°, 50°, 65° and 90° with nominal noise (δ), change one
  factor at a time. Try an isotropic axis, zero or quadruple initial
  momenta, a 0.025 N m plant rating, three Cartesian axes plus
  (1, 1, 1)/√3 with checked pseudoinverse, and Gaussian feedback
  (Box–Muller, σ = δ/3). Gaussian and 4δ are out-of-spec stress cases.
- At 20°, 35°, 50° and 65° run the baseline with estimate noise and
  feedback noise independently on or off. Also try nominal noise with
  2 N m s capacity and the torque curve extended flat at 0.02 N m from
  400 to 4000 rad/s. Require no stops or momentum clips in this comparison.
  Torque limits remain active.

Separate invalid and recovering holds, first inhibition to restart,
longest interruption and first-stop traces. Count true error quaternion
scalar sign changes, peak body rate and rating, curve and momentum clips.
Compare commanded and predicted body torque with delivered mean torque
−W Δh per second for wheel-axis matrix W. Measure active vector deficits
and angles where defined. Independent clipping can change the torque
direction. A [directional array envelope](https://ntrs.nasa.gov/citations/20090010227)
alone cannot establish closed-loop recovery.

## Decision criteria

1. Reproduce the first-seed [saturation controls](closed_loop.md#saturation)
   at 300 holds including clips, stops, 5/1/240 invalid observations and
   the rounded 177.92° peak. Match the extended prefix excluding the
   terminal command. Preserve frozen replay and release native adapter bytes.
2. For uniform half-width b > 0, each wheel with true pre-draw margin m
   passes with probability min(1, (1 + m/b)/2). Check zero, half and full
   margin, and deterministic acceptance for b = 0. Pool nominal primary
   baseline holds by number k parked. For parked wheels alone (p = 2⁻ᵏ)
   and all wheels (product of individual probabilities), require observed
   valid counts within 5√Σp(1−p) + 1 of Σp for ≥30 holds. This checks
   conditional innovations. While coasting freezes momentum, the expected
   additional draws for two consecutive successes from scratch are
   (1+p)/p², by conditioning on the next draw.
3. Require all six V1 gates for further research.
   - At most two paired losses of recovery per cell including stress.
   - Net gain with exact two-sided McNemar p < 0.01 in every in-spec
     comparison with baseline recovery below 95%. Screen cells separately
     without a familywise claim.
   - Bitwise equal outputs on every pair without a band intervention.
   - Preserve rejection beyond the band on both signs, including 0.201,
     nonfinite inputs, invalid flags and mixed faults.
   - Median active increment ≤5 ns on identical in-range inputs over
     seven release ABBA repetitions. Report clamping cost separately.
   - At least 95% recovery in every in-spec primary cell.

Allow a conditional recommendation only if solely the last gate fails,
every residual failure there has zero in-band rejections after first
stop and diagnostics implicate allocation or guidance under limited
authority. Otherwise any failed gate means no-go. No production change,
unloading, executive, integration or hardware inference follows.
