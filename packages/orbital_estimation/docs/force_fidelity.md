# Force fidelity for synchronous nadir guidance

## Registration before scoring

Keep the [receiver study](receiver_envelope.md) unchanged as the comparison.
Use its four independent padded full-force arcs, ground loader, nominal
zero EOP and second grid 0…1800 inclusive. Only synthesis and evaluation
see truth. Supply the research navigator with normalized coefficients from
the same [degree 20 field](https://doi.org/10.5880/ICGEM.2019.003)
(Brockmann, Schubert, Mayer-Gürr and Schuh, 2019, CC BY 4.0), GM, radius,
epoch and initial rotation. Advance the frozen celestial factor with Earth
rotation per [IERS chapter 5](https://iers-conventions.obspm.fr/content/chapter5/icc5.pdf).
Measure the maximum rotation difference every second through 1800 s.
No extrapolation claim. Keep the baseline observation and ground behavior.

At identical PV telescope signed changes from inertial J₂ (K0) through
field constants at fixed pole, rotated C₂₀ (K1), all zonals through 20,
all orders through 20, Sun, Moon, drag and radiation pressure. Check
closure to direct ground total and independent normalized recurrence
against the ground kernel with identical axes to 1e−14 km/s² vector
error. Compare centred five-point acceleration derivatives at strides
one and two, including rotation of both input and output in an analytic
gravity check. Require stencil agreement and closure against differentiated
velocities within .01 µdeg/s and .001 µdeg/s². Report vector and RTN
errors, normal acceleration divided by transverse speed, axes errors
and first crossings. Compare truncations separately against 20×20.

Price K0, K1, zonals through 3, 4, 6 (K2), and square fields through
2, 3, 4, 6, 8, 12, 16, 20 (K3). Require worst identical-PV residuals
≤ .20 µdeg/s and .01 µdeg/s² on every arc. Stop for review if any
individual environmental term exceeds .05 µdeg/s. At each commit fit
a quadratic to field minus K0 along its uncorrected K0 prediction at
0, 30, 60 s. Apply at every RK stage and differentiate at query time.
Keep the K0 gravity gradient for covariance. Test transport from truth
at each minute at seconds 0…60 including both sides of joins, alongside
ideal-field propagation. Require ≤500 µdeg, .25 µdeg/s and .01 µdeg/s².
Only if an identical-PV pass fails transport try cubic at 0,20,40,60.
Require identical predicted PV bits and missing or rejected join changes
≤.01 µdeg/s and .001 µdeg/s². Stop for review on discontinuity.

Use three paired alternating release runs on M1 Pro with copy baseline,
at least nine warm batches, median mixed query (0…59 s) ≤200 ns, report
0 and 60 separately. Require predict/correct including refresh ≤10/20 µs,
K0 regression ≤5%, no allocations, persistent/scratch ≤1024/4096 B,
stack ≤2 KiB, closed abort/LTO link without reachable panic and ≤32 KiB
including immutable tables. Rank passes by mixed query plus correct/60,
then smaller field. If none pass, diagnose the cheapest accuracy pass
or minimize max(rate/.20, angular acceleration/.01) at identical PV.

Repeat the receiver study's 16 mandatory points across A–D for W/O/G
and diagnostic G*, same seeds, E/L/D, challenges, both long windows,
expiry, consistency and unchanged matched controls. Repeat the earlier
Taylor J₂ synchronous experiment only as a baseline regression. Require
all receiver gates including ≤2 failures per thousand, Wilson lower
availability ≥.95, age-300 RMS and consistency for one non-diagnostic
filter across all points plus force and resource gates before a separate
host experiment. Report smaller passing subsets. Require exact replay
within a build and discrete agreement on identical prepared inputs in
Linux x86-64, continuous summary tolerance 1e−9 absolute plus 1e−10
relative. No ground rollout or closed-loop admission.

## Results and decision

**Go for a separate moving-nadir host experiment with 16×16 gravity and
the correlated filter G.** This was the cheapest tested field passing
both accuracy and resource screens. G passed all 64 mandatory arc and
receiver combinations. Its closest acquisition pass had 30 failures
with 32 allowed. Against 20×20 the remaining .051 µdeg/s on D is
comparable to the illustrative .023–.106 µdeg/s RMS tail above degree 20.
Confirm the choice against independent higher-degree data before treating
16×16 as sufficient beyond this comparison. Keep the original
recorded observation, estimator defaults and authority unchanged. Do not infer a measured receiver
envelope, continuous clearance, covariance calibration or hardware timing.

### What caused the rate miss

On B at 1200 s, the signed radial change from the navigator to the
ground forces was −1.398214 µdeg/s. The nonzonal terms contributed
−.825383, pole change −.379875 and higher zonals −.188426. The rest
was +.000205 from constants, −.001887 from the Sun, −.002846 from the
Moon, −.000003 from drag and zero from radiation pressure. At identical
PV the frame is unchanged. The rate change is normal acceleration
divided by transverse speed along the radial axis. The independent
vector calculation agreed to 1e−16 rad/s.

Peak absolute contributions in µdeg/s across all 1801 seconds follow.
Peaks occur at different times and cannot be added. The last two columns
are the largest vector norms over all arcs in mm/s² and mm/s³.

| Change | A | B | C | D | Acceleration | Jerk |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Constants | .000837 | .000212 | .000025 | .000741 | .000216 | 4.77e−7 |
| Pole | .284064 | .398303 | .198733 | .172312 | .08151 | .000235 |
| Higher zonals | .378564 | .315375 | .040617 | .280726 | .12915 | .000482 |
| All positive orders | .595726 | .969140 | .330106 | 1.235515 | .38508 | .001823 |
| Sun | .002650 | .003137 | .003393 | .003118 | .000514 | 5.82e−7 |
| Moon | .003631 | .004179 | .001372 | .007085 | .001375 | 1.39e−6 |
| Drag | .000358 | .000016 | .000001 | .000063 | .000894 | 1.08e−6 |
| Radiation pressure | .000322 | .000407 | .000443 | .000435 | .000090 | 1.18e−5 |
| Total relative to K0 | .981283 | 1.485517 | .349310 | 1.021645 | .37942 | .002043 |

The [ground evaluator](../../orbital_bench/dev/force_terms.exs) closed
to 1.84e−18 km/s². The two jerk stencils differed by at most 4.72e−6
µdeg/s² in the isolated terms. Against the velocity stencil the direct
total differed by at most 1.71e−6 µdeg/s and 1.78e−6 µdeg/s². For
inertial-to-body matrix M, write B = Mᵀ M′, using centred differences
of the timeline for M′. With inertial gravity gradient H, the rotating
field jerk H(v + Br) − Ba agreed with differentiated gravity to
3.46e−17 km/s³. This checks both rotation derivatives.

### Field and query costs

The [portable recurrence](../../../crates/orbital_estimation_navigation/src/gravity.rs) factors
out the complex longitude power of the Cartesian direction cosines.
It differentiates the remaining normalized recurrence in the vertical
direction cosine, projects the gradient onto the tangent plane and
adds the radial derivative. There is no polar division. Across all
truncations at common axes, acceleration agreed with the native ground
kernel within 4.03e−17 km/s². Advancing the initial rotation with
7.29211514670698e−5 rad/s differed from the nominal timeline by at most
9.63e−9 rad. The horizon starts at padded row four. The last commit
can sample the model through 1860 s to form its polynomial. Queries
after 1800 s return `Horizon`. Initialization and consecutive steps outside
the field interval return `FieldHorizon` without changing the estimate.

The caller supplies a field with storage for (order+1)(2 degree+2−order)/2
terms, then uses `Cache::new` with `Navigator::candidate` or
`Augmented::configured`. Rebuild the cache from the committed estimate
and configuration after initialization and every healthy step, including
a missed fix. The query uses neither future measurements nor previous
queries. Prediction and query share the same quadratic forcing, with
the J₂ gradient evaluated along the corrected trajectory for the STM.
The separate ideal comparison evaluates the rotating field directly
in one-second RK4 steps and differences it at ±.01 s along the local
velocity for jerk. K0 retains its original two-step integration.

Worst rate errors in µdeg/s. Truncation compares ground gravity alone
at identical PV against 20×20. Fixed includes the environmental omissions
and frozen axes. Direct and fitted include transport. Times in ns use
the white filter W, also used by O. Rank includes one correction per
60 queries. Every failure exceeded the fixed rate allocation.

| Degree/order | Truncation | Fixed | Direct | Fitted | Predict | Correct | Mixed | At 0 / 60 | Rank | Pass |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| K0 | — | 1.48552 | 1.48603 | 1.48603 | 616 | 1422 | 132.83 | 22.49 / 135.09 | 156.53 | No |
| 2/0 | 1.11483 | 1.12014 | 1.12051 | 1.12051 | 1001 | 1810 | 154.39 | 22.97 / 157.58 | 184.55 | No |
| 3/0 | 1.08355 | 1.07626 | 1.07711 | 1.07711 | 1009 | 1820 | 154.55 | 24.43 / 157.78 | 184.88 | No |
| 4/0 | 1.16808 | 1.16076 | 1.16076 | 1.16076 | 1019 | 1828 | 155.03 | 22.97 / 157.41 | 185.50 | No |
| 6/0 | 1.19765 | 1.19030 | 1.19031 | 1.19031 | 1042 | 1848 | 154.66 | 22.92 / 157.50 | 185.46 | No |
| 2/2 | 1.56148 | 1.55465 | 1.55488 | 1.55488 | 1026 | 1835 | 154.55 | 22.97 / 157.69 | 185.13 | No |
| 3/3 | 1.01803 | 1.01097 | 1.01324 | 1.01325 | 1053 | 1861 | 154.28 | 22.92 / 157.90 | 185.29 | No |
| 4/4 | 1.04777 | 1.04073 | 1.04105 | 1.04105 | 1086 | 1893 | 154.56 | 24.38 / 157.40 | 186.11 | No |
| 6/6 | .70254 | .69380 | .69381 | .69385 | 1171 | 1978 | 154.38 | 22.97 / 157.64 | 187.35 | No |
| 8/8 | .49504 | .48626 | .48632 | .48619 | 1289 | 2096 | 154.52 | 23.20 / 157.47 | 189.45 | No |
| 12/12 | .22062 | .21185 | .21216 | .21205 | 1631 | 2441 | 154.28 | 22.97 / 157.31 | 194.96 | No |
| 16/16 | .15765 | .14887 | .14888 | .14884 | 2143 | 2952 | 154.59 | 22.97 / 157.38 | 203.78 | Yes |
| 20/20 | 0 | .00890 | .00890 | .00939 | 2815 | 3624 | 154.85 | 22.97 / 157.50 | 215.25 | Yes |

Only D failed 12/12 at fixed PV, first at 674 s. The 16/16 peaks
on A–D were .13515, .10413, .06148 and .14887 µdeg/s. Its transported
maxima were 8.683 µdeg, .14884 µdeg/s and .001522 µdeg/s², with
3.14e−8 km/s² acceleration error and 4.69e−10 km/s³ jerk error.
Across all fields no transported frame exceeded 94 µdeg or angular
acceleration .00527 µdeg/s². No cubic fallback was needed. At missing
joins PV matched bitwise. The largest rate and angular acceleration
jumps were below 5.74e−7 µdeg/s and .000081 µdeg/s².

M1 Pro arm64, Rust 1.101 release. Alternate old/new, new/old, old/new.
Use medians of three medians, eleven retained batches of 30,000 calls
after one warm-up. Each candidate uses the same 30 prepared commits
twice. Copy is included in minute costs. K0 copy/predict/correct/mixed
went from 7.16/606.93/1399.82/133.60 to 6.80/616.17/1422.02/132.83 ns.
No paired predict, correct or mixed regression exceeded 2.41%.
The separately reported K0 zero endpoint rose from 17.20 to 22.49 ns,
with new run medians 22.49, 23.01 and 17.21. The 16/16 mixed run
medians were 155.21, 154.30 and 154.59 ns. Its copy cost was 8.33 ns.

With G, 16/16 cost 3066/4545 ns predict/correct including Earth rotation,
field evaluation and refresh. Mixed queries including PV, acceleration
and jerk took **154.94 ns** (154.54–154.97 across runs), 22.90 at zero
and 157.46 at 60. The 20/20 equivalent was 3736/5220 ns, 154.38 mixed,
23.24 at zero and 157.42 at 60. **Including the separate correction**
gives 230.69 versus 241.38 ns per second of trajectory. A combined
200 ns ceiling would reject both. The registered 200 ns ceiling applies
to the query, with separate minute limits.

No allocator calls. Persistent/scratch bytes were 440/1488 for W and
984/4080 for G. The 16/16 table including configuration occupies 5016 B,
20/20 takes 7512 B. Closed W/G images used 15688/20984 B before tables
and 944/1824 B stack, with 304 B query stack. G left only 224 B of
stack margin. The injected panic failed both links. G still exceeds the original minute filter partitions.

### Paired receiver results

Counts of passing arc and receiver pairs out of 64, K0 → 16/16. Every
availability and age-300 RMS screen passed. G* uses the actual error
parameters as a diagnostic. White G* reuses W.

| Filter | Consistency | Acquisition L | Nominal | Outage | Joint | All-arc points |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| W | 12 → 16 | 19 → 52 | 41 → 64 | 34 → 64 | 6 → 16 | 0 → 4 |
| O | 48 → 64 | 26 → 54 | 48 → 64 | 48 → 64 | 19 → 54 | 0 → 13 |
| G | 57 → 64 | 28 → 64 | 48 → 64 | 44 → 64 | 28 → 64 | 0 → 16 |
| G* | 55 → 64 | 28 → 64 | 41 → 64 | 35 → 64 | 27 → 64 | 0 → 16 |

W passed only the four white points across all arcs. O failed at
5 m and .05 m/s with (fraction, seconds) equal to (.5,900), (.9,300)
or (.9,900). For G every acquisition was available and both long windows
were complete with zero misses. The minimum availability Wilson lower
endpoint was .99617. The closest acquisition pass occurred on A at
5 m, .05 m/s, .9 and 60 s. The largest individual L error was 1.274
µdeg/s on D, seed 3006137. Nominal and outage maxima were .578 and .628
µdeg/s. Worst age-300 RMS fell from 31.84 m and .1245 m/s to 13.04 m
and .0256 m/s. Peak mean terminal NEES fell from 3.241 to 1.180 and
peak component mean-square ratio from 1.328 to .309. These low values
indicate conservative dispersion in this experiment. Keep covariance
out of admission decisions.

For white 5 m and .05 m/s with G all 16,384 attempts matched. E uses
one preceding correction, L two and D a restart. Rate RMS is in µdeg/s.
Each long column gives failed histories out of 1000.

| Arc | L misses K0 → fitted | Fitted E/L/D misses | L RMS K0 → fitted | Nominal K0 → fitted | Outage K0 → fitted |
| --- | ---: | ---: | ---: | ---: | ---: |
| A | 4625 → 24 | 261/24/252 | .9750 → .3931 | 0 → 0 | 2 → 0 |
| B | 5668 → 22 | 215/22/216 | .9908 → .3848 | 1000 → 0 | 1000 → 0 |
| C | 31 → 9 | 176/9/131 | .5123 → .3693 | 0 → 0 | 0 → 0 |
| D | 3789 → 21 | 260/21/219 | .9552 → .3909 | 0 → 0 | 0 → 0 |

The paired W L misses changed from 2607/3652/1/2019 to 0/1/0/2.
The early, missing-first, rejected-second and complete-outage challenges
refused acquisition. The missing acquisition fix kept attitude bits
and met both derivative jump limits. Expiry and terminal refusal held.
The matched controls reproduced. The separate Taylor baseline still
showed the long-correlation outage crossing at 1330 s, seed 927.
The frozen 10423 B minute replay and repeated host grids matched exactly.
Linux x86-64 reproduced the full force and transport summary byte for
byte on identical prepared inputs. There are no new committed data files.

### Limits and next experiment

The ground field stops at degree 20. As an illustration only, extrapolate
[Kaula's empirical coefficient variance](https://academic.oup.com/gji/article-pdf/199/2/800/6042769/ggu301.pdf#page=5)
of 10⁻¹⁰/n⁴ with independent isotropic terms. For circular radius r,
sum this variance times (2n+1)n(n+1)(R/r)²ⁿ/2 over n above 20 and
multiply its square root by circular angular speed. This suggests about
.023–.106 µdeg/s RMS in one tangential component at 800–400 km. It
is neither an observed tail nor a peak bound. Repeat against independent
higher-degree data before treating the measured margin as transferable.

Both sides use nominal zero EOP. For scale, [0.9 s in UT1](https://www.iers.org/iers/en/service/glossary/functions/glossary/L)
would rotate Earth by 66 µrad. [Bulletin A](https://maia.usno.navy.mil/ser7/ser7.dat)
of 24 December 2026 reported pole coordinates of .08347 and .35024
arcseconds on 21 December, about 1.75 µrad combined. Neither value was
applied to the January arcs. Secular pole drift alone at about 20″/yr
amounts to .27, 1.9 and 8 µrad in 1, 7 and 30 days, excluding nutation.
The static field omits tides. The [degree-two potential Love number](https://iers-conventions.obspm.fr/content/chapter6/icc6.pdf#page=5)
near .3 gives a lunar coefficient scale of order 10⁻⁸ from the mass
ratio times the cubed radius-to-distance ratio. Use time-dependent
gravity and real orientation for a longer validation. Measure actual
receiver errors, editing and gaps separately. In simulation replay the
selected estimate through acquisition and collection, checking clearance
and tracking at correction jumps. A history pass allows individual misses.

### Reproduction

Use the [receiver setup](receiver_envelope.md#reproduction), including
its local native libraries. From the repository root run the following.
The force controls and dense rows stay in the temporary directory.

```sh
dir=$(mktemp -d)
bench=packages/orbital_bench/dev
nav=crates/orbital_estimation_navigation
for mode in receiver terms; do
  (cd packages/orbital_estimation && ERL_FLAGS='+S 2:2' mix run ../orbital_bench/dev/estimation.exs "$mode" "$dir")
done
(cd "$nav" && python3 -B dev/receiver.py "$dir" && python3 dev/audit.py)
cargo build --release --locked --offline --bin observation_record
bin=target/release/observation_record
"$bin" receiver "$dir" forces >"$dir/scores"
for i in 1 2 3; do
  (cd "$nav" && NAV_TIME=1 cargo test --release --locked --offline --test resources &&
    NAV_FIELDS="$dir" cargo test --release --locked --offline --test resources) >"$dir/run.$i"
done
python3 -B "$bench/force_report.py" "$dir/scores" "$dir/run.1" "$dir/run.2" "$dir/run.3"
python3 -B "$bench/receiver_grid.py" mandatory >"$dir/jobs"
for degree in '' 16; do
  "$bin" receiver "$dir" "$dir/jobs" $degree >"$dir/raw$degree"
  python3 -B "$bench/receiver_report.py" "$dir/raw$degree" "$dir/report$degree" --mandatory
done
(cd "$nav" && uv run --offline --no-project --python 3.12.16 python -B ../../packages/orbital_bench/dev/navigation_queries.py)
```

For paired regression, preserve the release resources executable from
the pre-change checkout and run it with NAV_TIME in the alternating
order above. To check another build, supply its raw file as an extra
report argument using the same prepared directory. The 240 distinct jobs
may run in separate processes. Concatenate their raw streams. The report
emits per-cell decisions, controls, calibration and paired counts.

The [force stream](../../orbital_bench/native/observation/src/nadir/envelope/forces.rs)
indexes arcs from zero. Field suffixes count from K0 in table order with
an additional diagnostic 20/0 at index 5. Check rows give recurrence
error, rotation in radians and table bytes. Closure is in km/s². Peak
rows give peak rate time, first allocation crossing (−1 if absent),
signed normal contribution at the peak, frame/rate/angular acceleration
maxima in microdegrees and seconds, acceleration and jerk norms, then
absolute RTN maxima for acceleration and jerk in km and seconds and
the maximum normal contribution in µdeg/s. Only identical-PV comparisons
give a pure force decomposition.
