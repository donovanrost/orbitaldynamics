# Static gravity field reference

Run `./generate.sh` to regenerate the two Orekit CSVs. The script checks the
shared Orekit 13.1.7 and Hipparchus dependency hashes before compiling. The
synthetic ICGEM file is generated locally. Its digest is in `synthetic.sha256`.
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
