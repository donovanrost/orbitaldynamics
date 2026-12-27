# Wave-optics reference for Gaussian uplinks

This offline experiment checks the [uplink approximation](../../README.md#optical-ground-links).
It has no place in the Mix build or a contact search. It estimates **received power
as a fraction of launch power**, including propagation loss, for a point receiver
scaled by its collecting area. There is no extinction, mechanical jitter, tracking
error or detector model.

## Reproduce the comparison

From this directory, use Rust 1.91 or later. Only the first build needs access
to the crate registry. The simulator never fetches data.

```sh
cargo fetch --locked
cargo test --offline --locked
cargo test --release --offline --locked --lib -- --ignored --nocapture --test-threads=1
cargo run --release --offline -- 30 256 0.008 1536 6 818 12 taper 0.025 0.12 0.245
./sweep.sh /tmp/uplink-runs
```

The script runs the experiments sequentially and uses Python 3 (standard library)
to write `comparison.csv`. Allow several minutes and hundreds of MB. Choose an
unused output directory. Recompute the library columns and outage quantiles
separately from the package root with `mix run dev/wave_optics/library.exs`.

The positional arguments are elevation in degrees (`strong` selects daytime
30°), even grid size, pitch in metres, draws, threads, seed, subharmonic depth,
comma-separated switches and optional launch radii in metres. Without radii
the ten plotted widths are used. Keep the window wider than six radii, sample
the smallest beam, Fried length and Fresnel scale, then repeat with finer pitch
and a wider window. A larger window at fixed grid size also coarsens the pitch.

| Switch | Effect |
|---|---|
| `strong` | Daytime ground layer at the specified elevation |
| `tilt=g1:g2:…` | One gain in [0,1] per radius. Replace the auxiliary z fit with `tt_gain`, scaling both the geometric and centroid slopes. |
| `base` | Exact shifts, randomized spectrum, plane target |
| `fixed`, `legacy` | Regular FFT lattice, or that lattice with the three-level partial subharmonic pattern |
| `outer=25` | Example finite von Kármán outer scale in metres (default infinity) |
| `round` | Round each slant displacement to the closest grid point |
| `taper` | Raised-cosine amplitude guard over the outer eighth of each edge at every screen |
| `crop` | Propagate the central half-width of double-width screens, applying the guard after cropping |
| `finite`, `forward` | Add spherical target, or also propagate the four primary launches to the receiver |
| `nm=850`, `geo` | Change wavelength, or use the 36,000 km altitude, 3.7 arcsec, 25 cm receiver case |
| `hv`, `screen` | HV 5/7 integrated into 14 slabs or one 9 km layer of vertical strength 10⁻¹² m¹ᐟ³, both at 50 µrad |
| `modal=s1:s2:…` | Paired phase diagnostics with one isotropic tilt standard deviation per radius. Requires `tilt=` and an even draw count. |
| `pilot`, `raw` | Time transforms, or output individual draws for paired comparisons |

Each draw has its own SplitMix64 stream and separate layer seeds. A hash of
the seed and index prevents a seed increment from merely skipping a draw.
The same draw and layer at fixed window width share the randomized offsets,
subharmonics and every common signed Fourier index when pitch changes.
Reduction
is in draw order, with double precision throughout. Worker count does not affect
the result on a given build and machine. FFT SIMD and math libraries may differ
across targets. The CSV comment records the arguments and actual shift / FFT-band
separation pairs. The summary gives arithmetic mean, standard error, sample
variance divided by mean squared (SI), and nearest-rank lower quantiles divided
by mean. With 1,536 draws the 1% estimate uses rank 16. The 0.1% tail is unresolved.

## Calculation

The LEO setup follows [Osborn et al. (2021), Tables 1–2 and §§3–6](https://doi.org/10.1364/OE.413013).
Use 1550 nm, 10 arcsec point ahead, a 5 cm receiver and seven integrated layer
strengths J. Divide altitude, vertical strength and the 500 km satellite height
by sine of elevation. This flat geometry is inferred from the plotted vacuum
scale. The equivalent input to the curved library ray uses narrow triangular
layers with a slant Jacobian. The resulting Fried lengths are 6.76, 12.75,
19.32 and 3.71 cm at weak 10°, 30°, 90° and strong 30° respectively.

* Draw complex Gaussian coefficients of standard deviation
  √[0.023 × 0.423 k² J (f² + L₀⁻²)⁻¹¹ᐟ⁶] Δf per component, in cycles/m,
  then take the real part of the inverse sum. The central cell is recursively
  divided into nine, adding the eight outer cells at each level. The default
  uses a [random frequency offset](https://arxiv.org/abs/1905.07074) for the FFT
  lattice and independent uniform points within the subharmonic cells. This
  avoids exact periodic recorrelation in the ensemble. A single realization
  still has a discontinuity at the FFT boundary. The fixed lattice repeats
  every window width. Its subharmonics have longer periods. The
  [historical loop bounds](https://aotools.readthedocs.io/en/v1.0/_modules/aotools/turbulence/phasescreen.html)
  include only three nonzero cells per level. This sensitivity does not
  establish which method the authors used.
* Translate every spectral component by multiplying by exp(2πi fₓ θz).
  Propagate along both local axes through common frozen screens using the
  paraxial angular-spectrum transfer exp(−iπλ Δz |f|²). The plane beacons are
  at infinity. In the two-letter output the **first** letter selects the target
  and the second the beacon. `g` sums phases geometrically, `w` propagates the
  complex wave. `gg` collapses all screens to the pupil while retaining shifts.
* Launch G = exp(−r²/W²) at the waist. Modes are uncorrected (`free`),
  tip/tilt (`tt`), conjugate beacon phase (`ao`) and conjugate target-direction
  phase (`perfect`). Gain is unity. Geometric TT is a Gaussian-amplitude
  weighted plane fit. Wave TT uses ∫G Im(U*∇U)/∫G|U|² with spectral derivatives.
  The `disk` and `z` cross-checks fit a plane over radius W or with Gaussian
  weights, adding the wrapped wave-minus-geometric residual to continuous
  geometric phase. They are approximate when the residual crosses a branch cut.
* Reciprocity gives the on-axis amplitude from the **unconjugated** overlap
  ∫G C U, with correction C and reverse target field U. Multiply its squared
  modulus by receiver area and divide by launch energy and (λL)². A scintillating
  beacon leaves amplitude fluctuations even at zero offset. Reciprocity still
  holds. For finite range, replace the incident target by exp(iπr²/λd) and L
  by the remaining distance d from the highest layer. The forward check applies
  the transposed sequence and a chirp FFT of pitch λd/window. It verifies
  complex on-axis equality and Parseval energy before cropping. The nested
  square crops retain |index| below N/4, N/8 and N/16 in both axes. Only these
  columns renormalize each draw by the retained receiver-plane energy. The
  paper gives no unique receiver window or padding convention.

## Paired phase diagnostics

Use the same screens for both tilt gains, the auxiliary wave plane fit and
unity adaptive correction. For example, this smoke test uses a 4.5 cm radius
and an isotropic replacement tilt with about the same total variance as the
geometric unity-gain residual.

```sh
cargo run --release --offline -- 45 512 0.004 32 4 818 12 taper,strong,tilt=0.987,modal=0.247 0.045
```

This switch replaces summary output and excludes `raw`, `finite` and `forward`.
The `gg` and `ww` columns retain the usual received fractions. For the tilt
rows, `z` uses the same gain with the approximate wave plane fit described
above. The `centroid_dx` and `centroid_dy` columns give the applied beacon
slope difference (centroid minus geometric fit) times W/√2.

The remaining columns describe the geometric residual phase ψ. Weight by
G/∫G and use coordinates √2 x/W along the beacon shift and √2 y/W across it.
The columns from `x` to `yyy` are projections in radians on products of
orthonormal Hermite polynomials for independent standard normal coordinates.
For example, `xx` uses (X²−1)/√2 and `xy` uses XY. The column `v` is the
weighted variance in rad². Orthogonality holds on an infinite pupil. Check
window and pitch convergence before interpreting small coefficients.

Each real and imaginary pair gives the weighted average of exp(iψ) after
piston removal. Square its modulus for power relative to focused vacuum.
The unprefixed pair retains all modes. The prefixes `no_l`, `no_q` and
`rest` remove linear, quadratic or both sets of terms. For tilt control,
removing the residual linear term leaves the target with its own tilt removed.
Three more pairs replace the linear term while keeping higher orders fixed.

* `swap` exchanges both components between adjacent draws (0 with 1, 2 with
  3 and so on). Treat each pair as a block when estimating uncertainty.
* `rotate` keeps the magnitude and draws a uniform direction.
* `iso` draws independent Gaussian components with the specified standard
  deviation in radians. To match the trace, supply √(E[x²+y²]/2) from the
  residual coefficients for each radius. For a given draw and width, all
  modes share the same normal pair and `rotate` uses its direction.

### What changes the lower tail?

The following comparison uses 4,096 paired draws at 45° with the strong
profile. The values are 1% power in dB relative to each column’s own mean.
Each column uses the same geometric screens. The swap preserves the joint
distribution of the two tilt components while breaking their dependence on
the remaining phase.

```sh
cargo run --release --offline -- 45 512 0.004 4096 6 24401 12 \
  taper,strong,tilt=0.9870166392061221:0.9919834355444997:0.9961739951616408:0.9972269280466194,modal=0.24693030707854016:0.2804017320956655:0.405776232636144:0.4684453799540665 \
  0.045 0.07 0.17 0.245
```

|Control|W (cm)|Geometric|Remove tilt|Remove quadratic|Remove both|Swap tilt|
|---|---:|---:|---:|---:|---:|---:|
|Tilt, unity|4.5|−5.77|−5.31|−3.33|−2.54|−5.48|
|Tilt, minimum variance|4.5|−5.81|−5.31|−3.35|−2.54|−5.51|
|Tilt, unity|7|−11.98|−10.70|−6.74|−5.55|−11.87|
|Tilt, minimum variance|7|−12.22|−10.70|−6.76|−5.55|−11.87|
|Adaptive, offset beacon|17|−7.46|−1.86|−7.81|−1.14|−5.54|
|Adaptive, offset beacon|24.5|−10.01|−2.59|−12.14|−1.42|−7.78|

With tilt control, defocus and astigmatism account for much of the deep
fading. Even after removing both orders, the residual field fluctuates
more along one complex axis than the other. For centered field Z, the
ratio |E[Z²]|/E[|Z|²] is 0.89 and 0.83 at 4.5 and 7 cm. A circular
Gaussian would give zero. On the propagated paths the two tilt estimators
(`z` and `ww`) differ by at most 0.08 dB in these four point estimates.
The sample cannot resolve differences that small.

With adaptive correction, exchanging tilt between draws raises the
1% level by 1.9 and 2.2 dB. Approximate 95% bootstrap intervals from
2,000 resamples of whole draw pairs are 1.1–2.4 and 1.3–3.7 dB.
The tilt variance along the shift is about twice the transverse variance
even after the swap. Anisotropy alone cannot explain the change.
The linear and cubic coefficients along the shift have correlations of
−0.57 and −0.63. The swap breaks dependence on all higher orders and
does not isolate the cubic contribution.

As a separate check, sample a Gaussian field directly from the continuous
Kolmogorov covariance on pupil nodes, without randomizing Fourier
frequencies. In units of W, use the piston-independent covariance
−D(x−y)/2 for each layer and translate one argument for the target–beacon
cross covariance. Apply the same geometric controllers, remove piston,
factor the resulting covariance and draw independent normal coefficients.
At 0.115 W pitch inside radius 2.9 W, 65,536 draws gave 1% levels of
−6.17 and −12.13 dB for unity tilt and −7.22 and −10.45 dB for adaptive
correction, in order of increasing radius above. Swapping tilt raised the
adaptive levels to −5.63 and −7.43 dB. At 0.17 W pitch the corresponding
changes were 1.9 and 3.1 dB. The dependence therefore also appears in
a Gaussian phase model without the screen generator’s frequency mixture.

### Conditioning on low-order phase

An offline experiment tested whether the phase covariance could predict
deep fades while retaining the dependence seen in the swap. For the same
strong 45° geometry, let K be the covariance of the piston-removed residual
phase φ on the pupil. Each column of B contains a Hermite polynomial
multiplied by the normalized pupil weights. Use all nonconstant products
through total degree three for tilt control and degree two for adaptive
correction. For a = Bᵀφ, Gaussian conditioning gives

```text
R = K B (Bᵀ K B)⁻¹
C = K − R Bᵀ K
uⱼ = wⱼ exp(i (R a)ⱼ − Cⱼⱼ / 2)
```

Here w is normalized launch amplitude. The conditional field has mean
Σ uⱼ. Its centered fluctuation δ has moments
E[|δ|² | a] = uᴴ (exp(C) − 1) u and
E[δ² | a] = uᵀ (exp(−C) − 1) u, with entrywise exponentials and
subtraction. The approximation replaces δ by a complex Gaussian with
these two moments. The second allows unequal variances and correlation
between real and imaginary parts.

The table compares direct Gaussian phase draws with this approximation
using the same low-order coefficients. Each pair gives 1% and 0.1% power
in dB relative to its own mean, without amplitude scintillation. Each
case used 262,144 draws inside radius 2.9 W, at pitch 0.17 W for tilt
and 0.115 W for adaptive correction. The 0.1% estimates use rank 263.

|Control|W (cm)|Direct|Conditional|
|---|---:|---:|---:|
|Tilt, unity|4.5|−6.07 / −10.43|−6.08 / −10.17|
|Tilt, minimum variance|4.5|−6.12 / −10.52|−6.09 / −10.21|
|Tilt, unity|7|−12.05 / −20.94|−11.74 / −20.84|
|Tilt, minimum variance|7|−12.14 / −20.91|−12.03 / −20.93|
|Adaptive, offset beacon|17|−7.28 / −13.70|−7.24 / −13.71|
|Adaptive, offset beacon|24.5|−10.45 / −19.63|−10.49 / −19.57|

Both field moments matter. In a separate 65,536-draw check at pitch
0.25 W with unity tilt control and W = 7 cm, the direct 1% level was
−11.98 dB. Conditioning through degree three gave −12.02 dB. Forcing
E[δ² | a] to zero for circular speckle gave −10.94 dB.

These comparisons test the approximation on a common discrete pupil.
Pupil resolution matters separately. At 0.17 W pitch the direct adaptive
24.5 cm estimates were −10.62 and −19.41 dB. The trial stopped before
wave validation because preparing the distribution was too expensive.

A shortcut for tilt control would reuse the distribution of the target
field with its own tilt removed, indexed by turbulence strength and
radial offset. That assumes independent residual tilt. At 200 µrad point
ahead, unity gain and W = 4.5 cm, swapping tilt in 1,048,576 Gaussian
draws at 0.115 W pitch reduced the scintillation index from 0.433 to
0.381 including the same independent lognormal modulation. The 1% level
changed by only 0.25 dB. Agreement at one percentile can therefore hide
an appreciable change in variance.

## Validation and limits

The default tests cover Gaussian vacuum propagation, forward/reverse equality,
worker determinism, phase structure, injected tilt and independent tilt
variance, and collapsed Gaussian optical transfer at two shifts. The weak
thin-screen check compares plane-wave SI with 2.25 k⁷ᐟ⁶ J z⁵ᐟ⁶ and uplink SI
with the phase spectrum integrated against 4 sin²(πλzf²) exp(−2π²W²f²).
The latter follows by linearizing the field and taking the Gaussian overlap.
The edge guard matters in this small window. At 700 m the guarded estimates
are (2.979 ± 0.143) and (1.315 ± 0.066) × 10⁻⁶ for 768 draws. With 16,384
draws these become (2.713 ± 0.030) and (1.197 ± 0.013) × 10⁻⁶ against
2.706 and 1.190 × 10⁻⁶. Errors are one delta-method standard error.

The small 40² grid has a measurable low-frequency cutoff. With 50,000
draws, the fitted per-axis tilt variance is 520.5 ± 2.4 rad²/m² against
532.4 for the continuum and 522.4 after removing the central unsampled
frequency square. At 18 mm offset the same small grid overestimates
the continuum untracked and AO means by 0.036 and 0.011 dB, respectively.
These differences are resolved at high count.

[Reference values](reference.csv) are absolute dB and dimensionless SI from
Figs. 8 and 10, plus the mapped library mean. Blank means hidden. The marker
reading bands are ±0.3 dB and approximately ±10% for SI (±25% with a question
mark). The zenith AO curve overlaps perfect AO, so its hidden means are excluded.
The comparison uses ratios of arithmetic means, with paired delta-method
standard errors. Target and beacon columns change one path from gg. Interaction
is ww − wg − gw + gg in dB. Pitch, depth, rounding, seam and small
fixed-screen tests compare the same
draw indices at fixed width. Crops compare with the finite target. Changed
widths use independent seeds, complete samples and standard errors added in
quadrature. The 8 mm width checks use the matching 8 mm reference.
The separate crop and crop8 columns compare the wide propagation with a
central crop of exactly the same screens, each with its own guard. These
are paired propagation tests, distinct from cropping the receiver plane. Larger
fixed lattices and the 22.1 m window are coarse diagnostics only. The
expanded half-width starts at twice the baseline standard error. We add
the largest pitch, width, depth, split-half or matched boundary change
exceeding both 0.05 dB and two standard errors. It is a sensitivity allowance, not a confidence
interval for all modeling error.

### What reproduced

The simulation **does not reproduce the published curves as a set**. Of
145 readable means, 46 are within 0.3 dB and 55 overlap that band with
two Monte Carlo standard errors. Counts for weak 10°, 30°, 90° and strong
30° are 6/39, 11/38, 14/29 and 15/39 inside the band. All panels share baseline seeds, so these counts are correlated. No variant was selected
by closeness to a marker. The paper reports 5,000 realizations but does
not specify the exact screen generator or receiver window. Its perfect-AO
means at 4.5 cm exceed focused vacuum by 0.53 and 0.69 dB at 30° and 90°.
For a stationary lossless plane beacon the ensemble mean of |∫G |U||²
cannot exceed (∫G)² by Cauchy–Schwarz. Finite-window normalization need
not obey that bound.

Full correction at 24.5 cm gives the following dB values. The first two
columns are absolute received fractions. The next three are paired changes
from collapse and their interaction. The last two are absolute fractions.

|Profile|Library|Collapse|Target|Beacon|Interaction|Both ± SE|Paper|
|---|---:|---:|---:|---:|---:|---:|---:|
|Weak 10°|−60.65|−60.58|+0.08|+0.34|−0.18|−60.33 ± 0.12|−55.15|
|Weak 30°|−39.87|−39.97|+0.02|+0.20|−0.02|−39.77 ± 0.06|−37.08|
|Weak 90°|−30.86|−30.88|0.00|+0.06|−0.01|−30.83 ± 0.02|hidden|
|Strong 30°|−45.46|−45.52|+0.54|+0.76|−0.75|−44.97 ± 0.07|−46.49|

At weak 30° the finite-range term is +0.005 dB, rounding adds 0.17 dB,
the fixed grid without subharmonics adds 0.73 dB and the historical
partial pattern adds 0.63 dB. Normalizing by the innermost crop adds
0.37 dB relative to the finite result. At 10° the same changes are
+0.04, −0.08, +1.33, +1.09 and +4.39 dB. The half-width crop already
adds 4.22 dB at 10°. Much of this shift comes from renormalizing power
lost to the numerical guard. It cannot be attributed to the paper's crop. At strong 30° rounding alone
subtracts 0.38 dB at 4 mm pitch. The 19.2 mm ground-layer shift rounds
up to 20 mm here but down to 16 mm at 8 mm pitch. The innermost crop
adds 1.88 dB, away from the paper. These are separate perturbations, not additive corrections.

The baseline applies the edge guard to a 2.048 m window with 12 subharmonic
levels. At 24.5 cm, halving pitch from 8 to 4 mm changed weak 10°, 30°,
90° and strong 30° AO by −0.057, −0.011, −0.005 and −0.114 dB.
The two changes over 0.05 dB prompted use of 4 mm for weak 10° and strong
30°. Refinement to 2 mm moved these two AO results by −0.015 ± 0.002 and
−0.036 ± 0.001 dB respectively. At 10° the 12 and 14.5 cm TT shifts still
exceeded the 0.05 dB or two-standard-error tolerance. Perfect correction
at 10° lost 1.29 dB at 24.5 cm against 1.75 dB published. Collapse at 4 mm was −0.056 ± 0.068 dB from the
analytic strong AO mean. The +0.546 ± 0.016 dB net wave change and
−0.694 ± 0.008 dB coincident loss both exceed 0.5 dB.

Changing the window also changes the sampled spectrum. At strong 30°
and 4 mm pitch an independent 4.096 m window moved AO by +0.412 ± 0.255 dB,
of which +0.407 dB was already present in collapse. Holding the actual
screens fixed, moving only the guarded boundaries from 2.048 to 4.096 m
changed AO by −0.002 ± 0.001 dB and perfect correction by +0.001 dB.
At weak 10° and 8 mm pitch the same paired changes were +0.007 ± 0.039
and −0.017 ± 0.003 dB. These tests separate edge bias from screen
sampling. Six untracked means still moved beyond the tolerance under
deeper subharmonics. The 8.192 m diagnostic at 10° also showed six
unresolved changes in untracked means and also changed pitch to 8 mm.

For untracked collapse the screen is Gaussian conditional on the random
frequency positions. Averaging exp(−D/2) over those positions and Gaussian
pupil separations gave +0.004 to +0.022 dB against the library over all
40 baseline cases (50,000 draws per panel, SE ≤ 0.0032 dB). Exponentiating
the average structure function instead changed the means by at most
0.014 dB. This small mixture effect cannot explain the +0.43 ± 0.15 dB
direct estimate at weak 30° and 24.5 cm. The shorter runs share screens
across widths. Paper residuals are unadjusted. This check does not bound
errors in propagated power or in the TT approximation.

At strong 30° the untracked, TT and perfect SI values are 1.66, 1.22 and
0.0055 versus 1.51, 1.16 and 0.0053 read from the figure. Weak 30° offset
AO gives 0.278 versus 0.0184 and weak zenith 0.0484 versus 0.00146.
The mismatch is especially pronounced where high layers drive angular
decorrelation. Neither the individual cause nor the authors' exact
sampling choices can be inferred from this comparison.

The [package guide](../../README.md#optical-ground-links) compares outage
quantiles. Its rank bounds use order statistics 8 and 24 from the binomial
count at 1%. A first-order log-amplitude correction would lower the strong
coincident-beacon mean by about 0.78 dB. The runtime law retains the phase-only mean. Its 1% level is −0.75 dB
relative to vacuum, compared with −1.43 dB simulated. The mean bias
accounts for most of this difference.

For a high-count check including fractional tilt, run the command below.
The gains come from the library's minimum-variance tilt controller at each
width. The four primary outputs continue to use unity gain for correction.
Only slopes are scaled, avoiding a fractional multiplier on wrapped phase.

```sh
target/release/wave_optics 45 512 0.004 16384 6 24401 12 taper,raw,strong,tilt=0.9870166392061221:0.9919834355444997:0.9961739951616408:0.9972269280466194 0.045 0.07 0.17 0.245
```

### Independent checks

Repeat the held-out calculations with the following arguments after
`target/release/wave_optics`. Use each of `screen`, `hv`, `nm=850`,
`nm=1064` and `geo` in place of PROFILE. Also run the single screen at
43.5° and 90°.

```text
30 256 0.008 768 6 911 12 taper,PROFILE,raw 0.025 0.12 0.245
```

A weak-fluctuation calculation splits each phase spectrum at frequency f
into log-amplitude and phase via sin(πλzf²) and cos(πλzf²). For offset AO
at unity gain the real structure in the overlap is
D(ρ) + Dφ(ρ) − Dφ(ρ+s) − Dφ(ρ−s) + 2Dφ(s), where Dφ uses the cos² filter.
The imaginary term is the difference of the two log-amplitude/phase cross
covariances at ρ±s. Across the 42 AO and perfect means, the mean absolute
error of this approximation was 0.067 dB versus 0.272 dB for collapse.
The largest increase in absolute error was 0.16 dB. A separate
8,192-draw single-screen repeat at 30° and W = 12 cm (seed 1809) gave
−6.751 ± 0.042 dB relative to vacuum. The calculation moved from
−6.954 to −6.463 dB, worsening absolute error by about 0.09 dB. The improvement in
mean power does not address the separate fade discrepancy above.

At W = 24.5 cm the 850 and 1064 nm simulations give −40.84 and −40.01 dB
absolute, versus approximately −35.6 and −35.7 dB in Fig. 9. At GEO the
simulated −60.94 dB is below the partly obscured Fig. 7 marker near −59 dB.
These comparisons use the same slant convention as the LEO calculation.

The two extended checks use the same screen generator. At separations
0.245 to 6.575 m in a 2.048 m window, the average conditional spectral
structure was 98.7–99.8% of the Kolmogorov value with randomized cells.
The fixed lattice at 6.33 m gave 82.1% with full subharmonics, 15.9%
with the historical pattern and 0.14% without subharmonics. For a separate
downlink diagnostic, integrating intensity over clear disks lowered SI
from 0.209 at a point to 0.132 at 5 cm and 0.044 at 20 cm in weak 30°
turbulence (512 guarded draws, 8 mm pitch). This coarse check does not
cover obstructed apertures.

## Downlink pupil check

Run `cargo run --release --example downlink -- weak 30 256 0.008 1024 7 31415`.
Arguments are profile, elevation in degrees, grid side, pitch in metres, draws,
workers and seed. Profiles are weak and strong layered paths (`weak`, `strong`),
the first strong layer alone (`ground`), tenth-strength weak layers (`linear`),
weak at 850 nm (`850`), a 9 km layer (`screen`), integrated `hv`, or `high`
(HV at 2400 m with site-relative surface term and 819 nm wavelength).

The incident field is a plane wave. Each CSV row gives one independent draw
of point intensity followed by mean intensity on concentric pupils, diameter
5, 20, 40 cm in turn, each with central diameter fraction 0, 0.3, 0.5.
The high site adds a 1.016 m pupil clear and with a 0.33 m secondary.
Standard error output records wavelength, slant layers and pupil order.
Boundary pixels use 32 × 32 subpixels. The outer eighth of each side
has a cosine guard. Check pitch and window separately by doubling the
grid side with half and unchanged pitch, respectively, keeping the seed.
Take variance divided by squared mean across draws. Preserve paired rows
when estimating uncertainty in annular to clear ratios.

### Downlink validation results

The development panel used weak, strong and ground at 30° with seed
31415. The separate checks below used seed 99873, HV at 10°, 30° and
90°, the 9 km layer at 30°, the high site at 37°, strong at 10°, and
850 nm and linear at 30°. Each used 1,024 draws on 256² at 8 mm pitch
and 128 paired draws on 512² at 8 and 4 mm. The high site used 256
draws on 256² at 16 mm, 256 paired draws on 512² at 16 mm and 32 at
8 mm. The first 32 window pairs had insufficient precision for the
largest aperture. With 256 pairs the change in log SI on the obstructed
1.016 m pupil was +0.206 ± 0.260 (two standard errors). Its measured
annular/clear SI ratio was 1.159 against a prediction of 1.179.

A result was inconclusive if either log shift exceeded both ln(1.10)
and two paired standard errors. Of the remaining results, those with
two standard errors above ln(1.5) had low statistical power. We used
the delta method across independent draws, retaining paired covariance.

| Quantity | Passed / qualified | Low power | Inconclusive |
|---|---:|---:|---:|
| Pupil SI | 51/63 | 10 | 1 |
| Annular/clear SI ratio | 48/49 | 0 | 0 |
| Point SI | 3/4 | 3 | 1 |

The extended SI target was a factor of 1.5. Ratios and the linear
panel used 10% or two standard errors on the log scale. At R = 0.0213
the weak law passed 9/9 pupils and 6/6 ratios. Point SI was 0.02148
versus 0.01953, just over 10% high. The first-order value was 0.02126.

All qualified pupil misses were at 10°. Entries below give simulated /
extended SI, in order of increasing obstruction. Both point estimates
and the strong 5 and 20 cm rows had low statistical power.

| Profile | Diameter | Clear | ε = 0.3 | ε = 0.5 |
|---|---:|---:|---:|---:|
| HV | Point | 1.738 / 0.887 | — | — |
| HV | 5 cm | 1.290 / 0.647 | 1.268 / 0.638 | 1.219 / 0.625 |
| HV | 20 cm | 0.527 / 0.297 | 0.506 / 0.285 | 0.482 / 0.268 |
| HV | 40 cm | 0.219 / 0.131 | 0.211 / 0.124 | 0.202 / 0.117 |
| Strong | Point | 3.078 / 1.205 | — | — |
| Strong | 5 cm | 1.114 / 0.333 | 1.084 / 0.332 | 1.054 / 0.330 |
| Strong | 20 cm | 0.504 / 0.096 | 0.497 / 0.091 | 0.474 / 0.085 |
| Strong | 40 cm | 0.209 / 0.044 | 0.199 / 0.045 | 0.186 / 0.047 |

For the clear 40 cm pupil, dividing by point SI gives 0.126 / 0.147
for HV and 0.068 / 0.037 for strong. The point deficit dominates
the HV discrepancy. The strong case also has about 1.8 times too much
averaging. These decompositions inherit the uncertainty of the points.

### Saturation at low elevation

To repeat the 1550 nm plane-wave check, build the example in release mode.
For each of `hv` and `strong`, run the following with the same seed.

```sh
cargo build --release --example downlink
target/release/examples/downlink hv 10 512 0.004 1152 7 622731 moments > fine.csv 2> fine.info
target/release/examples/downlink hv 10 256 0.008 768 7 622731 moments > coarse.csv
target/release/examples/downlink hv 10 512 0.008 768 7 622731 moments > wide.csv
python3 downlink_stats.py fine.csv
python3 downlink_stats.py fine.csv --inner
python3 downlink_stats.py coarse.csv --paired fine.csv
python3 downlink_stats.py coarse.csv --paired wide.csv
```

In `moments` mode each row holds the first and second raw moments for
each receiver in the order above, then the same pairs for a smaller
interior. Use every pixel in the central ±384 mm square for the point
and a 7 × 7 lattice of pupil centres 128 mm apart. The inner check uses
±128 mm and 3 × 3 centres. The NumPy script pools moments before taking
ratios, uses the common prefix of paired draws and estimates uncertainty
across draws. Overlapping pupils and neighbouring pixels within a draw
are correlated. A is pupil SI divided by point SI.

| Profile | Point SI | 5 cm SI | 20 cm SI | 40 cm SI | A at 40 cm |
|---|---:|---:|---:|---:|---:|
| HV | 1.770 | 1.235 | 0.527 | 0.220 | 0.124 |
| HV, two log SE | 0.023 | 0.035 | 0.024 | 0.029 | 0.021 |
| Strong | 3.133 | 1.154 | 0.473 | 0.206 | 0.066 |
| Strong, two log SE | 0.017 | 0.034 | 0.024 | 0.029 | 0.020 |

The table uses clear pupils. The 2.048 m window leaves 0.768 m from the
centre to the start of the guard. Mean point intensity was 0.999 and
1.022 respectively, and 1.008 and 0.998 on the wider grid. The largest
absolute log shifts across point, pupils and ratios were 0.059 for
doubling the window, 0.031 for halving pitch and 0.056 for the inner
check. The strong 4 to 2 mm comparison (128 draws, 1024²) shifted point
SI by −0.015 in log units. Increasing subharmonic depth from 10 to 14
(`moments,depth=14`, 128 coarse draws) moved all log estimates by less
than 0.008. Small resolved changes remain within the 10% comparison
tolerance. Sampling errors alone do not bound grid bias.

Use `paired` and `refined` on the coarse grid for 384 draws to compare
14 and 28 HV slabs. The coarse phase sums each pair of child fields
at the original centroid. The refined path propagates between their
separately integrated centroids. Point and clear 40 cm log SI changed
by +0.003 and −0.006. For discrete strong layers, `moments,half` splits
each vacuum step in two without adding guards or turbulence. Eight
draws agreed to roundoff.

#### Single-screen cross-check

[Goodman and Narayan, equations 7–10 and Appendix B](https://arxiv.org/pdf/astro-ph/0509192)
give the Gaussian phase-screen fourth moment and its weak and strong
limits. Set the frequency separation to zero. In units of the Fresnel
radius √(z/k), let D(s) = U |s|^(5/3) and B = [D(s+q) + D(s−q)]/2 − D(s).
The spectrum is the two-dimensional Fourier transform in s of
exp(−D(q) + B). Remove the mean spike and integrate the term linear
in B analytically. Its spectrum is the weak spectrum times exp(−D(q)).
The remaining terms retain the nonlinear scattering on this screen.

`screen_integral.py` integrates the residual in polar coordinates using
Gauss–Legendre panels in q|s|, angular cosine quadrature and a smooth
radial cutoff. It restores the leading oscillatory contribution at
|s| = q lost to the cutoff. The analytic weak integral fixes
R = 0.7729362 U. This avoids rounding the two related constants
independently. No empirical fit enters the calculation.

Use Python with NumPy 2 and SciPy. The first two commands print R,
point SI, the leading strong limit 1 + 0.476 U^(−2/5), then clear and
30% obscured SI for each of 5, 20 and 40 cm. The asymptote applies
only at large U. The optional archive stores first and higher orders
per unit log spatial frequency for 81 log-spaced R values in [0.01, 20].
The comparison interpolates those spectra with a cubic spline in ln R.
It evaluates the extended formula directly at the same discrete nodes,
without the library’s elevation interpolation.

```sh
python3 screen_integral.py
python3 screen_integral.py --refine
python3 screen_integral.py --table /tmp/screen.npz
python3 screen_integral.py --compare /tmp/screen.npz fine.info
python3 -m unittest test_downlink
target/release/examples/downlink thin:4 10 512 0.004 256 7 182149 moments > single.csv
python3 downlink_stats.py single.csv
```

The normalized weak integral was 0.999960. Weak pupil factors agreed
with direct integration to 0.002% on the test pupils. Increasing the
radial order from 6 to 8, angular samples from 64 to 88, cutoff from
80 to 96 and doubling the q grid changed integrated SI by less than
0.002%. At R = 1,000 the point integral was 1.0291 against 1.0271
asymptotically. At R = 1.5, 4 and 10 the point integrals were 1.137,
1.497 and 1.325. Use `thin:1.5`, `thin:4` and `thin:10` to place one
screen at the same 1,140 m slant distance. At R = 10 the 4 mm clear
40 cm error of 0.099 in ln SI exceeded ln(1.10). At 2 mm (1024²,
512 draws) it fell to 0.007. All three point and 18 pupil comparisons
then passed within 10% or two standard errors.

#### Separated layers

For an offline comparison, select one screen location with probability
rᵢ/R, where rᵢ is the layer's contribution to R. Give that screen the
entire R. Since each realization group has unit ensemble mean, average
the single-screen spectra with these probabilities. For each screen
integrate against the squared annular filter at its own Fresnel scale.
This recovers the layered weak limit and is invariant to splitting a
coincident layer. It cannot describe propagation between layers.

At 10° the mixture predicted point SI of 1.156 for HV and 1.473 for
strong, and clear 40 cm SI of 0.167 and 0.063. The following independent
profile runs use 256 draws at 4 mm with seed 182149. The HV split is
at 800 m above ground. `double` keeps only the strong ground layer and
the 9,050 m layer. `uniform:R` places 16 equal-strength screens at the
midpoints of equal intervals over 30 km, normalized to the specified R.
The smaller window lost substantial mean irradiance for the strongest
uniform cases, so they are useful for checking boundary sensitivity.

| Screen group | Point SI | Clear 40 cm SI |
|---|---:|---:|
| `hvlow` | 0.280 | 0.00146 |
| `hvupper` | 1.241 | 0.218 |
| `ground` | 1.510 | 0.0122 |
| `upper` | 0.917 | 0.206 |
| `double` | 2.035 | 0.0757 |

The strong ground screen dominates R but the upper group alone
accounts for nearly as much 40 cm SI as the entire path. Point
fluctuations compound across separated layers. Multiplying independent
group intensities would give point SI of 3.81, above the simulated
3.13. The simple product also depends on the chosen grouping.

#### Independent profile and elevation checks

We fixed the single-screen mixture before these runs. Each used 384
draws at 4 mm on 512², with the first 192 seeds repeated on 256² and
512² at 8 mm. `day` halves the integrated strength of the lowest
strong layer. `850` keeps the weak layered profile. All four used the
same nine pupils as the 10° development runs. Mean I is the point
mean relative to unit incident intensity. SI pairs give wave / mixture.

| Profile | Elevation | Seed | Mean I | Point SI | Clear 40 cm SI |
|---|---:|---:|---:|---:|---:|
| hv | 8° | 510843 | 0.986 | 2.632 / 1.388 | 0.326 / 0.222 |
| hv | 12° | 510844 | 0.996 | 1.236 / 0.929 | 0.150 / 0.122 |
| day | 10° | 510845 | 1.023 | 3.100 / 1.475 | 0.211 / 0.101 |
| 850 | 10° | 510846 | 0.978 | 3.135 / 1.472 | 0.199 / 0.132 |

Across the four profiles, mean absolute ln error fell from 0.875 to
0.606 for point SI and from 0.785 to 0.472 for pupils. Only 1/4 points
and 13/36 pupils met the factor-of-1.5 target, below the required two
thirds in each group. The current extended model passed 0/4 and 2/36.
On the earlier high-site simulation the qualified pupil error increased
from 0.039 to 0.055, exceeding the allowed increase of 0.01.

Published comparisons are diagnostic only. For the two low-site 847 nm
pupil-to-point ratios, mean absolute ln error improved from 0.945 to
0.915. The mixture gave 0.104 and 0.031 against approximately 0.20 and
0.10. For the high-site 1.016 m and 26 cm pupil sessions, errors fell
from 0.523 to 0.461 and 0.181 to 0.153 respectively. These gains did
not meet the separate simulation requirements. The library retains
the extended model. See the [fade reserve examples](../../README.md#low-elevation-downlink-margins).

A supplementary check repeated the first 256 draws at 4 mm on 1024²
for cases whose mean point intensity differed from unity by more
than 2%. The wider window gave mean intensities of 1.014 and 1.001
for `day` and `850`, with maximum absolute log shifts of 0.040 and
0.076 respectively. On the original strong case a 0.135 shift for
a small pupil prompted extending the comparison to 768 pairs. Mean
intensity was then 0.998, point SI 2.998 and clear 40 cm SI 0.202.
The largest absolute log shift was 0.061. The tables retain the
original estimates so the scoring sample stays fixed.
