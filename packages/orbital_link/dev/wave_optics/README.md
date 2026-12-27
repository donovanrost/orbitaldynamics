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
cargo run --release --offline -- 30 256 0.008 1536 6 818 12 base 0.025 0.12 0.245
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
| `base` | Exact shifts, randomized spectrum, plane target |
| `fixed`, `legacy` | Regular FFT lattice, or that lattice with the three-level partial subharmonic pattern |
| `outer=25` | Example finite von Kármán outer scale in metres (default infinity) |
| `round` | Round each slant displacement to the closest grid point |
| `taper` | Raised-cosine amplitude guard over the outer eighth of each edge at every screen |
| `finite`, `forward` | Add spherical target, or also propagate the four primary launches to the receiver |
| `nm=850`, `geo` | Change wavelength, or use the 36,000 km altitude, 3.7 arcsec, 25 cm receiver case |
| `hv`, `screen` | HV 5/7 integrated into 14 slabs or one 9 km layer of vertical strength 10⁻¹² m¹ᐟ³, both at 50 µrad |
| `pilot`, `raw` | Time transforms, or output individual draws for paired comparisons |

Each draw has its own SplitMix64 stream and independent layer seeds. Reduction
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

## Validation and limits

The default tests cover Gaussian vacuum propagation, forward/reverse equality,
worker determinism, phase structure, injected tilt and independent tilt
variance, and collapsed Gaussian optical transfer at two shifts. The weak
thin-screen check compares plane-wave SI with 2.25 k⁷ᐟ⁶ J z⁵ᐟ⁶ and uplink SI
with the phase spectrum integrated against 4 sin²(πλzf²) exp(−2π²W²f²).
The latter follows by linearizing the field and taking the Gaussian overlap.
The edge guard matters in this small window. At 700 m the guarded estimates
are 2.72 and 1.18 × 10⁻⁶ against 2.71 and 1.19 × 10⁻⁶ respectively.

[Reference values](reference.csv) are absolute dB and dimensionless SI from
Figs. 8 and 10, plus the mapped library mean. Blank means hidden. The marker
reading bands are ±0.3 dB and approximately ±10% for SI (±25% with a question
mark). The zenith AO curve overlaps perfect AO, so its hidden means are excluded.
The comparison uses ratios of arithmetic means, with paired delta-method
standard errors. Target and beacon columns change one path from gg. Interaction
is ww − wg − gw + gg in dB. Other changes are relative to ww on the same draw
indices, except crops relative to the finite target. Different grid sizes
change the frequency samples. The expanded half-width adds the largest grid,
depth or guard shift exceeding both 0.05 dB and two paired standard errors to
twice the baseline standard error. It is a sensitivity allowance, not a confidence
interval for all modeling error.

### What reproduced

The simulation **does not reproduce the published curves as a set**. Of
145 readable means, 34 are within 0.3 dB and 47 overlap that band with
two Monte Carlo standard errors. Counts for weak 10°, 30°, 90° and strong
30° are 4/39, 11/38, 13/29 and 6/39 inside the band. No variant was selected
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
|Weak 10°|−60.65|−60.54|+0.07|−0.16|−0.08|−60.71 ± 0.12|−55.15|
|Weak 30°|−39.87|−39.86|+0.02|+0.15|−0.01|−39.70 ± 0.06|−37.08|
|Weak 90°|−30.86|−30.85|0.00|+0.03|+0.02|−30.79 ± 0.02|hidden|
|Strong 30°|−45.46|−45.38|+0.60|+0.63|−0.76|−44.91 ± 0.07|−46.49|

At weak 30° the finite-range term is +0.01 dB, rounding adds 0.16 dB,
the fixed grid without subharmonics adds 0.50 dB and the historical
partial pattern adds 0.32 dB. Normalizing by the innermost crop adds
0.43 dB relative to the finite result. At 10° the same changes are
+0.05, −0.09, +1.25, +0.77 and +2.68 dB. At strong 30° rounding alone
adds 1.34 dB and the smallest crop adds 2.87 dB, both away from the
paper. These are separate perturbations, not additive corrections.

The baseline uses a 2.048 m window and 8 mm pitch. Halving pitch moved the
four AO means by −0.33, −0.02, −0.03 and −0.31 dB on 384 paired draws,
all within two standard errors. Doubling the window at fixed pitch moved
them by +0.02, −0.12, −0.03 and −0.19 dB. Raising subharmonic depth from
12 to 16 moved them by less than 0.01 dB. **Window convergence is incomplete**
for some modes. Perfect correction at 10° lost 0.81 dB relative to vacuum
on the baseline, about 1.16 dB with double width or an edge guard, versus
1.75 dB published. The guard moved offset AO there by +0.47 dB. Allow for
edge effects even where the paired statistical error is small.

At strong 30° the untracked, TT and perfect SI values are 1.55, 1.17 and
0.0052 versus 1.51, 1.16 and 0.0053 read from the figure. Weak 30° offset
AO gives 0.279 versus 0.0184 and weak zenith 0.0447 versus 0.00146.
The mismatch is especially pronounced where high layers drive angular
decorrelation. Neither the individual cause nor the authors' exact
sampling choices can be inferred from this comparison.

The [package guide](../../README.md#optical-ground-links) compares outage
quantiles. Its rank bounds use order statistics 8 and 24 from the binomial
count at 1%. A first-order log-amplitude correction would lower the strong
coincident-beacon mean by about 0.78 dB. Keeping independent point scintillation
would then move the predicted 1% level from −10.18 to −10.96 dB relative
to vacuum, farther from the simulated −1.40 dB. A mean correction alone
does not resolve this failure.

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
error of this approximation was 0.10 dB versus 0.24 dB for collapse. It
did worse on the 9 km screen at 30° and W = 12 cm. The estimate changed
from −6.95 to −6.46 dB relative to vacuum against −7.02 ± 0.14 dB in
the simulation. This exceeds the 0.3 dB regression allowance on the point
estimates. The separate fade problem also remains.

At W = 24.5 cm the 850 and 1064 nm simulations give −40.68 and −39.87 dB
absolute, versus approximately −35.6 and −35.7 dB in Fig. 9. At GEO the
simulated −60.89 dB is below the partly obscured Fig. 7 marker near −59 dB.
These comparisons use the same slant convention as the LEO calculation.

The two extended checks use the same screen generator. At separations
0.245 to 6.575 m in a 2.048 m window, the average conditional spectral
structure was 98.4–99.5% of the Kolmogorov value with randomized cells.
The fixed lattice at 6.33 m gave 82.1% with full subharmonics, 15.9%
with the historical pattern and 0.14% without subharmonics. For a separate
downlink diagnostic, integrating intensity over clear disks lowered SI
from 0.218 at a point to 0.124 at 5 cm and 0.042 at 20 cm in weak 30°
turbulence (512 guarded draws, 8 mm pitch). This coarse check does not
cover obstructed apertures.
