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

The final differential is the difference of the two codes' changes in position
when Sun and Moon gravity is switched on. The values below use the position
vector norm.

| Arc | Third-body displacement (km) | Differential residual (mm), coarse / fine |
|---|---:|---:|
| LEO | 0.146197 | 0.01097 / 0.00186 |
| GEO | 104.4772 | 0.01591 / 0.03062 |
| Molniya | 41.4223 | 0.02574 / 0.05532 |

The GEO STM discrepancy against Orekit at seven days was 3.99e-10 and 3.70e-11
for the coarse and fine integrations. These are the largest component errors
divided by the greater of one and the absolute Orekit component. At one hour,
the Richardson differences against the analytic STM reached 6.33e-7 for GEO
and 8.46e-10 for Molniya, using the same normalization on the analytic component.

The analytic Sun uses the base longitude, equation of centre and range from
Montenbruck & Gill, with the equinox-of-date secular longitude term from
Montenbruck & Pfleger's MiniSun. The detector converts the ecliptic-of-date
direction to EME2000 using linearly interpolated annual IAU 2006 bases.
Across 1,801 monthly epochs, interpolation changed the unapproximated rotation
by at most 1.54e-10 rad in direction and 1.14 km in range.
[Satellite Orbits, §3.3.2](https://doi.org/10.1007/978-3-642-58351-3)
[Astronomy on the Personal Computer](https://doi.org/10.1007/978-3-642-03436-7)

Regenerate the monthly reference from native DE440 with the same pinned jars.

```sh
java -cp '/path/to/jars/*' SolarReference.java /path/to/native-data > solar_monthly.csv
```

On the first day of each month from January 1950 through January 2100, maximum
direction and range errors were 0.01055 degrees and 13,929 km. The analytical
provider rejects epochs outside that inclusive window. In the 30-day GEO comparison
with an identical DE440 Moon the final positions differed by 8.45 m.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
