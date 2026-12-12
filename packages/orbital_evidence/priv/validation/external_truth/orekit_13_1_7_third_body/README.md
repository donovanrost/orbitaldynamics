# Geocentric third-body gravity

Orekit 13.1.7 with Hipparchus 4.0.3 evaluates the native DE440 file independently
of the library's SPK reader. Use the JDK 21 and native data described in the
[DE440 reference](../orekit_13_1_7_de440/README.md). From this directory run

```sh
java -Xmx512m -cp '/path/to/jars/*' Generate.java /path/to/native-data ../orekit_13_1_7_gravity_field .
```

Initial epochs are 820497600 seconds past noon J2000 TAI. Vectors use EME2000
axes, km and km/s. Both codes use Sun, Moon and Jupiter-system GM values from
[NAIF's DE440 kernel](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/gm_de440.tpc).
The LEO arc holds the degree-20 GOCE field fixed in the integration axes to
isolate ephemeris effects. The GEO and Molniya arcs use Earth J2.

Each row in `spots.csv` gives elapsed seconds, orbit index, body index and
three acceleration components in km/s². The fourth position is cislunar.
Maximum relative acceleration differences over the three dates and four
positions were 8.4e-12 for the Sun, 1.3e-11 for the Moon and 2.2e-11 for
Jupiter's barycentre. Orekit differences include direct-minus-indirect
rounding and the frame/time realization.

Rows in `arcs.csv` give orbit index, perturbation flag, maximum integrator
step in seconds, elapsed seconds, Orekit evaluations for the interval,
Cartesian state, and (for perturbed GEO) the row-major 6×6 STM. Both codes
use Cartesian DOP853. The test checks positions, velocities, the difference
between runs with and without third-body gravity, and the GEO matrix.

| Perturbed arc | Duration | Step caps (s) | Final position residuals (mm), coarse / fine | Elixir stage evaluations, coarse / fine |
|---|---:|---:|---:|---:|
| LEO | 1 day | 30 / 15 | 0.00868 / 0.00045 | 34,608 / 69,168 |
| GEO | 7 days | 120 / 60 | 0.0144 / 0.0256 | 60,540 / 121,008 |
| Molniya | 7 days | 120 / 60 | 0.462 / 0.0455 | 62,184 / 121,020 |

An independent 80-digit decimal direct-difference oracle in the astro package
covers zero displacement, tidal conditions, and close encounters. Across its
nonzero fixtures the conditioned evaluation has a maximum relative error of
5.1e-16. The direct evaluation reaches 1.9e-11 at LEO for Jupiter's barycentre.
Applying the rationalized formula alone near the solar encounter reaches 5.7e-9.

The analytic Sun comparison uses the 128 TDB/EME2000 solar rows already
checked into the DE440 reference. From January 1 through December 6, 2026,
maximum direction and range errors were 0.00963 degrees and 12,204 km.
In the 30-day GEO comparison with an identical DE440 Moon the final positions
differed by 8.45 m. These are measured errors over the sampled dates.
