# Static gravity field reference

Run `./generate.sh` to regenerate the two Orekit CSVs. The script checks the
shared Orekit 13.1.7 and Hipparchus dependency hashes before compiling. The
synthetic ICGEM file is generated locally. Its digest is in `the generator inputs of dataset.json`.
The degree-20 GOCE model also runs through Orekit's ICGEM reader.

Each spot row gives field, body-fixed position (km), noncentral acceleration
(km/s²), and the nine row-major position derivatives (s⁻²). Orekit evaluates
the acceleration using Holmes–Featherstone and differentiates the vector
using Hipparchus Gradient. The 84 locations span three radii and seven
latitudes for four field configurations.

Orbit rows give degree, body frame, elapsed seconds, EME2000 Cartesian state
(km and km/s) and, for the degree-20 uniform case, the row-major Cartesian
STM. The two degree-70 cases differ only in orientation. The IERS case uses
the observed Bulletin B records in the neighboring mission-baseline fixture.
The synthetic model includes the monopole once in each propagator.

Run `python3 potential_oracle.py` to regenerate `oracle.csv`. It differences
a scalar potential in 70-digit decimal arithmetic with a step of 1e-10 km.
The sparse degree-360 field isolates the highest supported degree at the
equator and both exact poles. These are generated reference values.

## GOCE coefficients

Brockmann, Jan Martin, Till Schubert, Torsten Mayer-Gürr and Wolf-Dieter
Schuh (2019), *The Earth's gravity field as seen by the GOCE satellite –
an improved sixth release derived with the time-wise approach*, GFZ Data
Services. The original header and its attribution are included. The
coefficient values are unchanged. The fixture truncates the model from
degree 300 to 20 and removes trailing whitespace.
[Dataset](https://doi.org/10.5880/ICGEM.2019.003) ·
[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)

The original ICGEM file was retrieved on 2026-12-11 (Pacific). Its SHA-256
is `b53e84b1d93a57cf627b61b709a303be03e80251ebd0a8700cfc73ca404dfd02`.
[Source file](https://icgem.gfz.de/getmodel/gfc/48b3a4a83f17db2621744774a594ce60f2f8583847e2330a1e08f036483a24de/GO_CONS_GCF_2_TIM_R6.gfc)

```sh
awk '$1=="max_degree" {print "max_degree 20"; next} $1!="gfc" || $2<=20' GO_CONS_GCF_2_TIM_R6.gfc |
  sed 's/[[:space:]]*$//' > goce20.gfc
```

## Measured agreement

Each spot error divides the Euclidean acceleration difference or Frobenius
Hessian difference by the norm of Orekit's **noncentral** result. The
acceptance bounds are 1e-12 and 1e-10, respectively. The worst latitude can
differ between the two quantities.

| Field | Acceleration error | Latitude | Hessian error | Latitude |
|---|---:|---:|---:|---:|
| Synthetic 20 | 2.09e-15 | 0° | 8.14e-14 | −89.9999° |
| Synthetic 70 | 3.36e-15 | +30° | 1.40e-13 | −89.9999° |
| Synthetic 120 | 5.59e-15 | +60° | 1.47e-13 | −89.9999° |
| GOCE 20 | 2.37e-15 | +60° | 3.04e-13 | −89.9999° |

| Degree-360 oracle position (km) | Acceleration error | Hessian error |
|---|---:|---:|
| (6380, 0, 0) | 3.82e-14 | 3.86e-14 |
| (0, 0, 6380) | 4.42e-12 | 4.45e-12 |
| (0, 0, −6380) | 4.42e-12 | 4.45e-12 |
| (4500, 300, 4500) | 2.48e-14 | 2.41e-14 |

The oracle uses a 2e-11 normwise bound. Its high-degree zonal and tesseral
terms expose precision loss at both poles. The ordinary spot cases use
realistic radii and compare with an independently differentiated expansion.

| Six-hour orbit | Peak position (mm) | Peak velocity (mm/s) |
|---|---:|---:|
| Uniform, degree 20 | 0.00364 | 0.00000407 |
| Uniform, degree 70 | 0.363 | 0.000397 |
| IERS, degree 70 | 0.905 | 0.000988 |

For degree 20 the largest column residual divided by max(1, reference column
norm) was 1.95e-12 against a bound of 1e-8. The largest absolute entry in
ΦᵀJΦ − J was 1.09e-9 against 2e-7. Elixir and Rust returned identical spot
and orbit residuals on the measured host.

### Separating integration and orientation effects

The ordinary Elixir arc caps its step at 60 s and the Orekit arc at 30 s.
Both were repeated at 10 s with identical initial Cartesian states and
output epochs. The 10 s Orekit states are in `tight.csv`. Values are peak
position differences in mm at the sampled epochs.

| Orientation | Elixir 60 vs 10 s | Orekit 30 vs 10 s | Elixir vs Orekit, both 10 s |
|---|---:|---:|---:|
| Uniform | 0.3645 | 0.00075 | 0.00226 |
| IERS | 0.9091 | 0.00071 | 0.01396 |

Halving Elixir's step cap again to 5 s moved the IERS arc by 0.00072 mm
and the uniform arc by 0.00091 mm. The matched-frame control and the
self-convergence runs put the largest part of the ordinary residual in
integration. The 0.014 mm tight IERS difference includes the field response
to the independent frame implementations and remaining numerical error.
The neighboring baseline measures frame disagreement directly at a point.
Its displacement is a different observable from six hours of integrated
gravitational acceleration.

At each epoch the ordinary position difference is the sum of three vector
differences through the two tight states. The test budgets 0.950 mm for
Elixir step refinement, 0.002 mm for Orekit step refinement and 0.020 mm
for cross-code disagreement at the tight IERS cap. Their norm bounds sum
to 0.972 mm, leaving 0.028 mm within the 1 mm end-to-end bound.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
