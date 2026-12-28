# Receiver errors on independent arcs

## Registration before scoring

This host experiment tests whether the [minute filter](navigation_step.md)
can support broader receiver assumptions. Keep the recorded observation,
shadow-only authority, 60 s ticks, q = 1e−11 km²/s³, gate above 20.06 and
inclusive 300 s horizon. Only the simulator and evaluator see truth.

### Evidence and grid

Use independent inertial axes and independent position and velocity errors.
The per-axis standard deviations p (m) and v (m/s) are synthetic translations.

- [Montenbruck et al.](https://elib.dlr.de/48508/1/IAA_B60501.pdf)
  give order 10 m for kinematic single-frequency position.
  [Flight data](https://arxiv.org/abs/1611.04683) give 3.10 m 3D RMS,
  2.81 m radial. Use 5 and 2 m per axis. Neither isotropic model is a
  guaranteed bound. Even 2 m misses that radial scale.
- [Independent assessment, table 3.2](https://www.dlr.de/de/rb/medien/publikationen/publikationen/gsoc-dokumente/tn_0305.pdf/@@download/file/TN_0305.pdf)
  gives Doppler standard deviations 0.02–0.05 m/s and 0.07 m/s 3D RMS,
  carrier-derived velocity about 0.02 m/s 3D. Use 0.01–0.05 m/s as
  synthetic axis scales. Larger p and v are stress values. Omit RTN
  anisotropy, −12.7 m radial bias and −0.05 m/s timing bias.
- [Broadcast errors](https://doi.org/10.1002/navi.416) drift about
  0.5 m/h and jump about 0.5 m. This motivates correlation but supplies
  no solution time constant. Omit jumps. Add stationary first-order
  Gauss–Markov noise of variance fσ² and coefficient ρ = exp(−60/τ)
  to white noise of variance (1−f)σ², including at initialization.
  All fractions and times are stress assumptions. All missing patterns
  are synthetic. The cited 2–12 min first fix and 10–15 min cold start
  do not specify dropout rates. No restart model.

Test the region p = 2–5, v = .02–.05, f = 0–.9, τ = 60–900 s at
16 mandatory points. Use all four white endpoint pairs and both (5,.05)
and (2,.02) at each of {.5,.9} × {60,300,900}. Test smaller regions
by retaining either or both paired scales and truncating the upper f
and τ endpoints on that grid, always including white and all applicable
mandatory points. Rank by number of mandatory points then larger f, τ
and p. No interpolation to untested points.

Sweep v at p = 5 over .01,.02,.03,.04,.05,.06,.08,.10,.15,.20,.30,.50,
extending to .80 then 1 if frame crossing is still absent. Sweep p at
v = .05 over 2,5,10,20,50. Do both for white and (.9,900). At (5,.05)
sweep τ at f = .9 including 3600, and f at τ = 900 including white.
Also diagnose (10,.08,.5,300) and independent drops .02 and .10 in
gated runs at (5,.05) white and (.9,900). Extra cases only diagnose.
For each screen and each acquisition, nominal and outage experiment,
report adjacent pass/fail values in either direction, or no crossing,
per arc and under intersection across arcs.

### Models and truth

All candidates know the declared marginal σ. W uses diagonal σ² for
prior and fixes. Write d = (1+ρ)/(1−ρ), with endpoints l,h at 60,900.
O multiplies both covariances by 1 + .9(h−1), bounding the peak discrete
spectrum. G uses full white σ² plus a bias with variance .9σ²√(h/l)
and d = √(lh). Following [García Crespillo et al., section III](https://arxiv.org/abs/2009.09495),
the stationary spectrum dominates at zero and Nyquist, sufficient since
cross multiplication gives an affine difference in cosine. Neither argument
guarantees consistency under nonlinear propagation, model error or editing.
Diagnostic G* alone knows actual f and τ, reducing to W for white.

Initialize G and G* at first fix with zero bias. For white and bias model
covariances W₀,B use orbit block W₀+B, cross block −B and bias block B.
Propagate the joint square root with diag(Φ,ρI), independent acceleration
and bias increments, and observe orbit plus bias. Check against independent
dense Joseph updates through a gap.

Use ground DOP853, [degree/order 20 gravity](https://doi.org/10.5880/ICGEM.2019.003)
(Brockmann, Schubert, Mayer-Gürr and Schuh, 2019, CC BY 4.0),
atmospheric drag with synthetic weather, solar and lunar gravity and
cannonball radiation pressure with shadow. Use four geometries around
400 km at 53.13°, 550 km near sun synchronous, 800 km near polar and
eccentricity .02. Require tolerance halving and x86-64 reproduction
within 1 mm and 1 µm/s. Compare J₂-only propagation with Taylor at the
[query limits](navigation_derivatives.md). Report 60 s model offsets.
Differentiate padded velocities symmetrically for acceleration and jerk.
Require two stencil widths to agree within 1% of each guidance limit,
moving windows clear of shadow edges if necessary before scoring.

### Decisions

Pair draws across models and cells, including omitted fixes. Use consecutive
seeds starting at 3,000,000 for acquisition, 4,000,000 for long histories,
5,000,000 for unedited consistency and 6,000,000 for positive controls.

- With 1000 unedited histories measure mean terminal orbit NEES at tick
  ten and mean fifth NIS. On Taylor J₂ plus random discrete Q use (5,.05)
  white and .9 at 60,300,900. Require both means in [5.787197,6.216592]
  for matched cases and below or equal to the upper limit for O and G.
  On deterministic full-force arcs screen terminal NEES ≤6.216592 and
  each orbit mean square including bias ≤1.09 times predicted variance.
  These empirical checks apply to O and G. Report W and G* too and
  withhold expansion on observed W inconsistency.
- Repeat [E/L/D](../../orbital_bench/dev/nadir_convergence.md) on 16,384
  histories. Require both preceding corrections for L, latch refusal,
  score before acquisition correction. Repeat early refusal, missing first,
  rejected second, missing acquisition and complete outage challenges.
  Report matched RMS, discordance and exact paired probabilities descriptively.
- Score 1000 histories every second in minutes 20–30 including both
  sides of joins and separately 0–300 s from actual last acceptance
  through minute 20 with fixes withheld. Check expiry one ns later and
  terminal refusal at the next step. Count fixed-window losses. Require
  age-300 RMS ≤50 m and ≤0.3 m/s.
- Use actual nadir guidance against independent axes. Require ≤2 failed
  histories per thousand reached L, and ≤2 per thousand long attempts
  separately for each window. Fail on any rotation, inertial rate or
  acceleration error above 5000 µdeg, 1 µdeg/s or 0.1 µdeg/s².
  Require 95% Wilson availability lower endpoint ≥.95 in each experiment.
  At left acquisition and minute coast ages project covariance through
  frame and rate by central differences. Report vector RMS ratios,
  component one and three sigma coverage and exact-state force effects.
  No covariance decision.
- Require every arc and mandatory point plus costs. Prefer W then O
  then G. Otherwise report largest passing registered subset or no-go.
  No admission to the closed loop.

Use at least nine warmed release batches with copy baseline, three paired
runs for ≤5% W/O regression, zero allocations, abort/LTO link without
reachable panic, fusion or red zone, ≤2 KiB stack and ≤32 KiB code and
constants. Keep 10/20 µs predict/correct and 200 ns query (0–59 s),
reporting endpoints separately. Within 8 KiB caller data allow G 1024 B
persistent and 4096 B scratch, reporting failures against the old 512 B
and 2048 B partitions. Require unchanged minute and observation replay,
exact direct and tape replay, ≤64 KiB new anchors reproduced on Linux
x86-64 and comparison of discrete outcomes. Dense truth remains temporary.

### Clarification on 2026-12-28

After seeing white rate misses, isolate the field error at identical PV
on the evaluator side. Report the normal acceleration difference, radial
and in-plane angular-rate contributions, and first crossing age. Check the
elapsed GPS grid at every ground row. This attribution adds no selection
rule and changes no inputs, scores or limits.
