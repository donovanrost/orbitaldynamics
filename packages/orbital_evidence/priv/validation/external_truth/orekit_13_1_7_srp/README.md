# Solar radiation pressure and eclipse contacts

Generate.java uses Orekit 13.1.7, its Hipparchus dependencies, the native JPL DE440
ephemeris and UTC history. From this directory, regenerate with a Java 21 JDK and
directories containing the jars and Orekit data.

```sh
java -Xmx512m -cp "$OREKIT_JARS/*" Generate.java "$OREKIT_DATA" .
```

The Elixir comparison reads the committed DE440s excerpt independently. Both runs
use EME2000/J2000 axes, spherical Earth with radius 6378.1363 km and GM
398600.4418 km³/s², 100 kg mass, 10 m² area, Cr 1.3 and pressure 1361/c Pa at
1 AU. Vectors in the CSVs use km and seconds. Dates count TAI seconds from
2000-01-01 12:00:00 TAI. Reproduce with `SRP_METRICS=1 tools/test --only-changed
orbital_evidence -- test/orbital/srp_test.exs` from the repository root.
[Orekit radiation force](https://www.orekit.org/site-orekit-13.1.7/apidocs/org/orekit/forces/radiation/SolarRadiationPressure.html)

## Accelerations

Each spots.csv row records case index, time, observer position, acceleration,
Sun position and Moon position. Errors below are vector norms divided by the
local full-sun acceleration. The shared-input column uses Orekit's exported body
positions. The independent-input column uses the Elixir SPK reader.

| Case | Shared input | Independent input |
|---|---:|---:|
| Sunlight | 1.74e-16 | 3.31e-12 |
| Earth umbra | 0 | 0 |
| Earth penumbra | 2.48e-11 | 2.45e-10 |
| Moon penumbra | 7.34e-15 | 3.05e-9 |
| Moon umbra | 0 | 0 |
| Moon annular | 8.34e-10 | 8.65e-10 |

The annular case places a synthetic observer 410000 km behind the Moon with a
10 km transverse offset. Containment and the antumbra margin are also checked
against synthetic apparent discs in the astro tests. Mutually intersecting
foreground silhouettes use a separate numerical area oracle.

## Differential arcs

arcs.csv records orbit index, force enabled, step cap, epoch, duration and initial
and final position and velocity. Gravity and gravity-plus-SRP runs start on
2026-03-20 at 12:00 TAI. The metric is the difference between the two
implementations' SRP-on minus SRP-off endpoint displacements.

| Orbit | Duration | Step caps (s) | Residuals (mm), in cap order |
|---|---:|---|---|
| LEO | 1 day | 30, 15, 2 | 57.171, 13.481, 0.016 |
| GEO | 7 days | 120, 60, 8 | 8.471, 1.690, 0.057 |
| Molniya | 7 days | 120, 60, 8 | 42.718, 2.071, 0.357 |

With SRP enabled, the ordinary caps needed 37531 RHS calls (LEO), 62648 (GEO)
and 64870 (Molniya). Orekit registers each force model’s event detectors during
numerical propagation. Its radiation force installs umbra and penumbra detectors
per occluder with ±1e-10 rad margins and derivative resets. The Elixir stepper
reintegrates to the geometric contact. Coarse-cap residuals therefore include
differences in the integration across contacts, including the force quadrature
before each restart. With Elixir switching disabled, the ordinary-cap residuals
were 563.015, 5.708 and 189.965 mm, respectively.
[Orekit 13.1.7 sources](https://repo.maven.apache.org/maven2/org/orekit/orekit/13.1.7/orekit-13.1.7-sources.jar)

## Contact times

At 2026-08-12 17:46 UTC the test observer is on the sunward intersection of
the Moon–Sun axis with a geocentric 7000 km sphere. Its velocity is horizontal
along the normalized position cross inertial z direction, with circular speed.
The fixture starts 1800 s earlier and follows the Kepler orbit for 6000 s.
Orekit uses EclipseDetector with a 5 s maximum check interval and 10 ns root
threshold. Elixir uses a 5 s trajectory cadence and the same initial Cartesian
state. contacts.csv stores lunar, inner and exit flags, epoch, elapsed contact
time and initial state. Lunar totality lasts 21.82764 s. With SRP enabled and default DOP853,
both lunar umbra contacts became step endpoints within 0.24 µs of the independent
1 s capped trajectory contacts. The final positions differed by 2.49 mm.

| Occulter | Contact | Absolute ingress error (µs) | Absolute egress error (µs) |
|---|---|---:|---:|
| Earth | Outer | 0.230 | 0.234 |
| Earth | Umbra | 0.213 | 0.234 |
| Moon | Outer | 3.737 | 1.226 |
| Moon | Umbra | 2.104 | 2.196 |

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
