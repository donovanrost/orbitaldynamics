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

After seeing white rate misses, isolate the force-model error at identical PV
on the evaluator side. Report the normal acceleration difference, radial
and in-plane angular-rate contributions, and first crossing age. Check the
elapsed GPS grid at every ground row. This attribution adds no selection
rule and changes no inputs, scores or limits.

## Results and decision

**No-go for broadening.** None of the 16 mandatory points passed all
four arcs with any model, including the matched diagnostic. There is
no passing registered subregion. Retain the original recorded baseline.
The earlier [two-fix result](../../orbital_bench/dev/nadir_convergence.md)
still reproduces on its shared J₂ field. Its 1.3% acquisition margin
does not transfer even to white errors on independent dynamics.

At acquisition, the discrepancy at **identical PV** alone used 86–90%
of the 1 µdeg/s screen on arcs A, B and D (.8910, .9004 and .8612
µdeg/s respectively). At the start of
the 550 km nominal window, a normal acceleration discrepancy of
0.185 mm/s² produces 1.398 µdeg/s about the radial axis. All 1000 nominal
white W histories missed rate in both long windows. The first seed missed
at 1200 s, age zero, in both. No frame or acceleration screen failed
anywhere in the grid. Changing receiver covariance alone cannot remove
the omitted-force discrepancy. Next compare field truncations at fixed PV and
price the necessary orientation, acceleration and jerk against 200 ns
before repeating receiver or closed-loop trials.

### Independent dynamics

The [ground generator](../../orbital_bench/dev/receiver_truth.exs) starts
on 2026-01-06 UTC at hours 0, 2, 4 and 6. Each starts at the ascending
node with the listed radius above 6378.1363 km, circular except for the
last perigee. Use the same 250 kg spacecraft and synthetic weather, the
nominal Earth orientation timeline rotating the body-fixed field into
J2000 and the same solar and lunar ephemeris excerpt. These are four
synthetic combinations. They do not isolate inclination from altitude,
epoch or longitude. GPS elapsed seconds and frame matched at all 1809
rows of each run. Scenario zero is padded row four, so fix and reference
at second t use the same row t+4. The navigation clock uses elapsed
nanoseconds with a common origin. No time-scale rate conversion enters.

| Arc | Height km | Inclination / node ° | 60 s mismatch m / mm/s | Rate at L | Peak rate 1200–1800 s | Peak time s | Peak normal difference mm/s² | Peak angular acceleration error µdeg/s² |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| A | 400 | 53.13 / 0 | .208 / 6.93 | .8910 | .2562 | 1442 | .0343 | .00256 |
| B | 550 | 97.6 / 70 | .323 / 10.88 | .9004 | 1.3982 | 1200 | .1850 | .00405 |
| C | 800 | 89 / 150 | .215 / 7.28 | .3459 | .3033 | 1309 | .0394 | .00128 |
| D | 460 | 35 / 250 | .393 / 13.31 | .8612 | .7814 | 1800 | .1024 | .00186 |

The mismatch compares two ground integrations from their common start.
Rate columns in µdeg/s and the final two columns compare differentiated
axes at identical full-force PV, applying the analytic J₂ field and its
directional derivative only in the [evaluator](../../orbital_bench/native/observation/src/nadir/envelope/diagnostics.rs).
The frame difference is zero. The rate difference equals δa_N divided
by transverse speed along R. The remaining vector was below 3e−11 µdeg/s
over these windows. This measures the combined effect of omitted gravity
terms, drag, radiation pressure and third-body forces. Nonzonal and
higher-degree gravity are plausible contributors. Attribution requires
switching terms separately at fixed PV. The discrepancy does not set a
lower bound on individual noisy errors.

Halving all tolerances at maximum step 5 s changed PV by at most
4.32e−11 km and 5.26e−14 km/s. Linux x86-64 regeneration differed by
at most 1.32e−11 km and 1.88e−14 km/s. Zonal-only integration passed
the Taylor checks at 4, 30 and 60 s on all four arcs. Five-point centred
velocity differences at strides one and two seconds agreed throughout
the scored interval to zero rotation, 3.70e−6 µdeg/s and 3.04e−6 µdeg/s²,
including the failing seconds. No window was moved.

### Consistency and performance on the mandatory grid

Each control entry is mean terminal NEES / fifth NIS. The unedited
matched controls passed both sides. O and G passed the upper screens.
G* is diagnostic only. Use the same polar normal sampler as the
observation recorder, one GM and one white draw per component per epoch,
including outages. Draw independent drop indicators at seed + 10,000,000.
The [Taylor generator](../../../crates/orbital_estimation_navigation/dev/receiver.py) supplies
separate Gaussian process increments for the positive control.

| τ s, f = .9 except white | W | O | G | G* |
|---|---:|---:|---:|---:|
| White | 5.983 / 6.172 | 2.375 / .287 | 2.451 / 3.243 | 5.983 / 6.172 |
| 60 | 8.398 / 5.406 | 2.501 / .262 | 2.660 / 2.378 | 6.163 / 5.871 |
| 300 | 13.033 / 4.442 | 2.815 / .220 | 3.013 / 1.293 | 6.125 / 5.965 |
| 900 | 14.644 / 4.048 | 2.949 / .196 | 3.106 / .967 | 6.065 / 6.042 |

Pass counts below are out of 64 arc and receiver pairs. Consistency
includes all six component ratios. Small mean NEES can hide a biased
component. L is reached acquisition accuracy, N is the nominal window
and outage is the coast from last acceptance. All mandatory availability
and age-300 RMS screens passed. The final column applies all screens
together, including descriptive consistency for W and G*.

| Model | Consistency | L | N | Outage | Joint |
|---|---:|---:|---:|---:|---:|
| W | 12 | 19 | 41 | 34 | 6 |
| O | 48 | 26 | 48 | 48 | 19 |
| G | 57 | 28 | 48 | 44 | 28 |
| G* | 55 | 28 | 41 | 35 | 27 |

For example, at (5,.05,.9,900), W mean NEES ranged from 13.20 to
13.83 over the arcs, O from 1.43 to 3.33, G from 1.75 to 3.24 and
G* from 5.33 to 5.73. Worst component ratios were 3.75, 1.48, 1.31
and 1.08 respectively. Worst 300 s RMS in m and m/s was 27.7/.105,
46.2/.156, 31.5/.124 and 21.6/.093. The extra dispersion charged by
O weakens editing and can cost accuracy. The bound applies to receiver
inputs. It does not bound deterministic force-model errors.

### Acquisition, convergence and loss of coverage

White W at 5 m and .05 m/s, 16,384 attempts per arc. The matched subset
requires the first two updates and D's update. D restarts at the first
measured fix. E and L use 120 and 180 s respectively. The last column
counts histories failing anywhere in each long window out of 1000 attempts.

| Arc | L reached | L misses | Matched | E/L/D misses | E/L/D rate RMS µdeg/s | L only / D only | N / outage misses |
|---|---:|---:|---:|---:|---:|---:|---:|
| A | 16334 | 2607 | 16322 | 3703/2605/5188 | .953/.949/.982 | 375/2958 | 0/31 |
| B | 16333 | 3652 | 16318 | 10752/3650/5761 | 1.046/.965/.992 | 602/2713 | 1000/1000 |
| C | 16330 | 1 | 16315 | 55/1/55 | .522/.468/.522 | 0/54 | 0/0 |
| D | 16338 | 2019 | 16320 | 933/2017/3857 | .818/.928/.956 | 366/2206 | 7/2 |

Each L versus D exact paired p was below 1e−12. Retaining information
helped here, but delaying acquisition also changed geometry. On D the
earlier arm outperformed L. On B at f = .9 and τ = 900, G missed 4705
of 16384 versus O's 7763. With white errors G missed 5668 versus
O's 3572. Neither model dominates. The nominal correlated challenge
on every arc and model refused early acquisition, missing first,
rejected second and all missing. Missing acquisition preserved
the left reference bits. A total outage expired at 360 s.

For W on the white nominal point, 4, 2, 3 and 2 histories respectively
lost the last minute of fixed coverage. The age-aligned outage still
checks each available coast through 300 s, expiry one nanosecond later,
the terminal step and refusal thereafter. Earlier terminal loss stays
in the availability denominator. At 10% independent drops, W reached
as few as 13222 acquisitions in white and 13265 in correlated trials.
Both had a minimum 893 complete fixed outages per thousand. Drops
are separate stress runs, without unedited consistency scoring.

### Calibration and crossings

For each reached L prediction, take the predicted factor before correction.
At coast ages 0, 60, …, 300 s use the factor at the corresponding minute.
Differentiate the rotation vector relative to the true axes and the inertial
rate using ±1 m and ±1 mm/s coordinate perturbations. Multiply the Jacobian
by the orbit factor. For each vector report √(sum squared error / sum
projected variance) and count per-axis errors inside one and three
projected standard deviations. Include the unremoved force-model error. The
following ranges span the four arcs at white (5,.05).

| Model | L rotation ratio | L rate ratio | Age zero rate ratio | Age 300 rate ratio |
|---|---:|---:|---:|---:|
| W | .702–.767 | 1.048–2.086 | .935–4.362 | .444–1.189 |
| O | .193–.215 | .294–.590 | .507–2.179 | .538–.996 |
| G | .472–.510 | .647–1.206 | .638–2.812 | .406–1.054 |

At L on B, O covered all 16384 x and z rates within one σ but zero y
rates. All three axes were inside three σ. Even a small vector ratio
can conceal poor directional calibration. Do not use these projections
to waive the history or validity checks.

**Across all arcs**, every candidate crossed the L rate screen between
.01 (pass) and .02 (fail) m/s in the white velocity sweep. All other
rate sweeps failed throughout under intersection across arcs, including
both long windows. Frame and acceleration passed throughout, even at
the .80 and 1.00 m/s extensions. The largest observed rotation was
2092 µdeg rounded up and acceleration stayed below .00786 µdeg/s².
These results include the filter changing its assumed measurement
variance with the declared scale. They do not bound fixed-tuning error.

Below each entry gives L, nominal, outage in order. A plus or minus
denotes initial pass or failure. Each pair is an adjacent transition,
toggling that result. A sign alone means no crossing. Velocity is in
cm/s, position in m, time in s and f in tenths. Subscript 9 denotes
(.9,900), subscript 0 white. M is G*. These are component accuracy
brackets only. Availability and consistency are separate.

| Model, arc | v₀ | v₉ | p₀ | p₉ | τ | f |
|---|---|---|---|---|---|---|
| W A | +1/2, +50/80, +2/3 | −, +, +1/2 | −, +20/50, − | −, +5/10, +2/5 | −, +, − | −, +, − |
| W B | +1/2, −, − | −, −, − | −, −, − | −, −, − | −, −, − | −, −, − |
| W C | +6/8, +, + | +3/4 30/50, +, + | +20/50, +, + | +2/5, +10/20, +5/10 | +60/300, +, + | +0/5, +, + |
| W D | +1/2, +3/4, +5/6 10/15 | −, +2/3 10/15, +3/4 10/15 | −, +2/5, +5/10 | −, +2/5, +2/5 | −, −, − | −, −, +0/5 |
| O A | +2/3, +, + | −, +, + | −, +20/50, +20/50 | −, +10/20, +5/10 | −, +, + | −, +, + |
| O B | +1/2, −, − | −, −, − | −, −, − | −, −, − | −, −, − | −, −, − |
| O C | +6/8, +, + | +3/4 30/50, +, + | +20/50, +, + | +2/5, +10/20, +5/10 | +60/300, +, + | +0/5, +, + |
| O D | +2/3, +, + | −, +, + | −, +20/50, +10/20 | −, +5/10, +5/10 | −, +, + | −, +, + |
| G A | +1/2, +, +5/6 | −, +, + | −, +20/50, +5/10 | +2/5, +10/20, +5/10 | −, +, −300/900 | −, +, + |
| G B | +1/2, −, − | −, −, − | −, −, − | −, −, − | −, −, − | −, −, − |
| G C | +5/6, +, + | +, +, + | +5/10, +, + | +5/10, +10/20, +10/20 | −60/300, +, + | +, +, + |
| G D | +1/2, +, + | −, +, + | −, +10/20, +10/20 | +2/5, +5/10, +5/10 | −, +, + | −, +, + |
| M A | +1/2, +50/80, +2/3 | −, +, +4/5 | −, +20/50, − | +2/5, +10/20, +2/5 | −, +, −900/3600 | −, +, − |
| M B | +1/2, −, − | −, −, − | −, −, − | −, −, − | −, −, − | −, −, − |
| M C | +6/8, +, + | +, +, + | +20/50, +, + | +5/10, +10/20, +10/20 | +, +, + | +, +, + |
| M D | +1/2, +3/4, +5/6 10/15 | −, +4/5, +5/6 10/15 | −, +2/5, +5/10 | +2/5, +2/5, +5/10 | −, −900/3600, −300/900 | −, −, +0/5 5/9 |

### Host cost and replay

M1 Pro arm64 release, Rust 1.101. Alternate old/new, new/old, old/new.
Each entry gives the median of three medians in ns, eleven warm batches
of 30,000 calls per run. Includes the copy in predict and correct.
W and O share the identical code path. G timings use rounded design
parameters and prepared accepted measurements.

| Path | Copy | Predict | Correct including prediction | Query 0–59 s | At 0 | At 60 |
|---|---:|---:|---:|---:|---:|---:|
| Original | 6.93 | 632.01 | 1471.12 | 144.34 | 17.56 | 142.61 |
| W/O | 7.37 | 622.41 | 1457.92 | 140.06 | 17.88 | 141.48 |
| G | 14.00 | 1577.16 | 3098.28 | 138.34 | 18.18 | 138.44 |

No paired W/O predict, correct or mixed query regression exceeded 5%.
G met all host time limits. Zero allocator calls. Persistent/scratch
bytes were 360/1488 and 904/4080. **G fails both original partitions.**
Its 5152 B total fits the research allocation. The separate closed links
used 11548/16148 B of sections and 704/992 B stack respectively, 144 B
for query. The panic sentinel trapped the negative probes. Neither link
had undefined symbols, fused operations or below-stack accesses.

The [joint filter](../../../crates/orbital_estimation_navigation/src/correlated.rs) keeps the
orbit marginal first, with 57 additional packed entries. It uses a
12×24 prediction array and reuses the storage for the 18×18 correction.
The independent scalar Joseph test shares the verified transition only.
It checked every joint state and covariance entry through four missing
minutes and a return at age 300 s. The 3333 B prepared tape with its
expected records reproduced on Linux x86-64. Existing 10423 B minute
exchange SHA-256 remained
`45a5047a2137f61aa997dbec1c117f67cf9ee8094a476bc52bc4f8c890e06da4`.
All 13 original moving input/output pairs and closed-loop regressions
reproduced, including local and two-worker placement. G remains outside
the observation. No hardware or operational claim follows.

### Reproduction

Use the repository toolchain, locally prepared optional gravity and
atmosphere native libraries and Python 3.12 or later. The generator
accepts FORCE_LIBS pointing to a common directory containing both
loadable libraries. Default paths are the release directories used by
the existing estimation experiment. Run from the root with a writable
temporary directory.

```sh
dir=$(mktemp -d)
(cd packages/orbital_estimation && ERL_FLAGS='+S 2:2' mix run ../orbital_bench/dev/estimation.exs receiver "$dir")
(cd crates/orbital_estimation_navigation && python3 -B dev/receiver.py "$dir")
cargo build --release --locked --offline --bin observation_record
bench=packages/orbital_bench/dev
for extension in '' 80 100; do
  python3 -B "$bench/receiver_grid.py" $extension
done >"$dir/jobs"
target/release/observation_record receiver "$dir" "$dir/jobs" >"$dir/raw"
python3 -B "$bench/receiver_report.py" "$dir/raw" "$dir/report"
(cd crates/orbital_estimation_navigation && NAV_TIME=1 cargo test --release --locked --offline --test resources && python3 dev/audit.py)
```

The extensions reproduce the completed sweep. For a new experiment,
check for a frame crossing before adding each extension. Jobs are
independent. Concatenate separate output files if splitting the list.
The [report reader](../../orbital_bench/dev/receiver_report.py) checks
completeness, positive controls and joint passes. It emits the following
scratch tables from the [scorer](../../orbital_bench/native/observation/src/nadir/envelope.rs).

- `control.csv` holds the 16 control means and six component ratios.
- `cell.csv` holds all 780 distinct model, arc and receiver rows. M
  reuses W on white. Arc indices 0–3 mean A–D. MSE columns divide by
  predicted variance. Drop rows omit the unedited experiment. Each
  window includes availability, failures, component counts, maxima,
  worst seeds and Wilson endpoints for availability. Matched fields
  contain counts and RMS. Pair columns give left-only and right-only
  failures and two-sided exact p (extreme tails can underflow). First
  times and acceptance ages refer to the first failing seed in traversal
  order, with zero time for no miss.
- `cal.csv` holds the 5460 projection bins. Bin zero is L, bins 1–6
  are the coast. Divide coverage counts by the row's sample count.
- `brackets.csv` gives all per-arc and combined component transitions.

To compare platforms, regenerate ground files in a second directory.
Pass both directories to the Taylor script to compare PV without
rewriting controls. Run the scorer with the same prepared inputs on
both builds and pass the second raw file as the last report argument.
See the [existing closed-loop commands](../../orbital_bench/dev/moving_nadir.md#reproduction)
and [navigation tests](navigation_step.md#host-decision-and-reproduction).

### Sensitivity to regenerating truth

Holding the scorer build fixed and substituting independently regenerated
Linux arcs changed one diagnostic E classification. On B, G* at
(2,.02,.9,60), seed 3012335, the rate was 0.9999999998080118 versus
1.0000000002640148 µdeg/s. Matched E misses changed from 3613 to
3614, E-only against L from 3509 to 3510 and E-only against D from
3443 to 3444. The report comparison intentionally rejects those three
count differences. No L, N or outage classification, consistency decision,
coverage count, bracket or go/no-go changed. Keep identical prepared
inputs for replay. Ground trajectory tolerances alone cannot guarantee
identical threshold decisions.

The matched acquisition log flags rates within 1e−8 µdeg/s of the limit.
The only other such case was G on B at (5,.02,.9,900), E seed 3004693.
Both values exceeded the limit (1.000000008490451 and 1.000000008938586).
Repeating all jobs with identical prepared inputs on the same host
reproduced the complete score stream byte for byte.

See the [force fidelity study](force_fidelity.md) for attribution and query costs.
