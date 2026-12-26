# GMAT physical mission baseline

The same circular orbit starts at 2024-04-12 12:00 UTC in GMAT R2026a and the
[retained Orekit run](../orekit_13_1_7_itrf_eop_mission_baseline/README.md).
After two hours the largest sampled inertial separation is **65.75 m**. Changing
the J2 axis in the library accounts for that difference to **0.45 µm** on this
grid. GMAT evaluates gravity about the Earth-fixed pole of date. Orekit uses
the EME2000 Z axis. Precession alone tilts the pole by about 2.4 mrad.

From `packages/orbital_evidence`, run the offline check with

```sh
mix run -e 'IO.inspect(Orbital.Evidence.ExternalTruth.GmatMissionBaseline.verify(), limit: :infinity)'
```

The result contains a v2 comparison report and controlled differences. The
generator below is manual. No external tools or downloads enter the tests.

## Peaks over 25 samples

Each cell gives peak / bound. State units are metres and m/s. Station units
are metres of range and degrees of geometric elevation. Bounds apply to
this two-hour arc only. The raw limits detect changes to a known disagreement.

| Pair and quantity | Position or range | Velocity or elevation |
| --- | ---: | ---: |
| Library DOP853 – GMAT, matched inertial | 2.76e-7 / 5.96e-7 | 3.54e-10 / 6.68e-10 |
| Library – GMAT, same-state FK5 | 0.0002854 / 0.00035 | 4.055e-5 / 4.5e-5 |
| Library – GMAT, propagated EarthFixed | 0.0002854 / 0.00036 | 4.055e-5 / 4.6e-5 |
| Library – GMAT, station | 0.0002443 / 0.0003 | 1.50e-9 / 2e-9 |
| Library DOP853 – Orekit, inertial | 1.70e-7 / 0.001 | 1.95e-10 / 1e-6 |
| Library RK4 – Orekit, inertial | 0.01562 / 0.036001 | 1.854e-5 / 3.6001e-5 |
| Library – Orekit, same-state CIO | 0.0004883 / 0.002 | 8.67e-7 / 2e-6 |
| Library RK4 – Orekit, propagated ITRF | 0.01563 / 0.052 | 1.867e-5 / 5.2e-5 |
| Library RK4 – Orekit, station | 0.007512 / 0.052 | 6.05e-8 / 1e-5 |
| GMAT – Orekit, raw inertial | 65.74644 / 66 | 0.075444 / 0.076 |
| GMAT – Orekit, raw fixed | 64.80408 / 65 | 0.073189 / 0.074 |
| GMAT – Orekit, inertial closure | 4.45e-7 / 8e-7 | 5.48e-10 / 1e-9 |
| GMAT – Orekit, fixed closure | 0.0005851 / 0.0009 | 4.123e-5 / 4.6e-5 |

The two time-growing inertial policies show their final bounds above. For
GMAT use 2e-8 + 8e-11 t metres and 2e-11 + 9e-14 t m/s with t in seconds.
For the retained RK4 comparison use 1e-6 + 5e-6 t and 1e-9 + 5e-9 t.
The Orekit values come from `ItrfMissionBaseline.comparisons/0` with full CIO
rates. The older fixture notes describe an earlier velocity convention.

We compare MJ2000Eq and EME2000 components numerically. This does not
establish physical frame identity. The matched arm precesses those numbers
directly using nominal FK5, without applying the library's EME2000 bias.
It rotates each position into EarthFixed, evaluates the existing central
plus J2 force, then rotates acceleration back. Both library integrations
use DOP853. Closure subtracts the matched minus baseline library vector
from GMAT minus Orekit **before** taking norms. In fixed coordinates each
library run uses its own transform. Closure measures attribution and is
algebraically the difference of two matched errors.

| Controlled change | Peak m | Peak m/s |
| --- | ---: | ---: |
| Fixed J2000 J2 axis to FK5 Earth-fixed axis | 65.74644 | 0.075444 |
| Linear pole and UT1 with left LOD to centred library interpolation | 0.01482 | 1.662e-5 |
| Direct precession to EME2000 through GCRS bias | 0.78282 | 0.0008777 |
| Biased nominal FK5 to IAU 2006/2000A CIO with observed dX/dY | 1.51393 | 0.001643 |

The last three changes use identical matched inertial states in sequence.
Peaks occur at different times and cannot be added as vectors. GMAT uses
IAU 1976/1980 with no pole offsets, zero nutation update interval, and spin
adjusted by LOD. The 40.55 µm/s velocity peak is consistent with
the 40.77 µm/s spin-only versus full-rate gap recorded in the earlier Orekit
fixture notes.

At each epoch project the same-state position residual (library minus GMAT)
onto (y, −x, 0) using GMAT EarthFixed coordinates. Divide the fitted angle
by 7.292115e-5 rad/s. The largest absolute equivalent offset is 0.71442 µs
at 7200 s and the largest orthogonal remainder is 12.1 nm at 2400 s.
The 0.2854 mm position peak is almost entirely rotation about Z. This is
consistent with rounding in double-precision date and sidereal calculations
(about 2.3 GMAT date ulps at peak), without uniquely locating the cause.
The returned `swaps.sidereal` lists every offset and remainder. All arms use only central gravity and
J2. Higher degrees, drag, SRP, tides and third-body forces are absent.

## Generator and provenance

Run from this directory with Docker, curl, shasum, tar and Python 3. The
first invocation downloads the [release](https://sourceforge.net/projects/gmat/files/GMAT/GMAT-R2026a/)
into `$XDG_CACHE_HOME/orbital-gmat` (default `~/.cache/orbital-gmat`).

```sh
./generate.sh /tmp/gmat-states.txt
cmp states.txt /tmp/gmat-states.txt
```

[generate.sh](generate.sh) verifies the Ubuntu x64 archive SHA-256 and
pins the Ubuntu 22.04 image by digest. The archive also matched published
MD5 `ec496a0319657fa2c079d7e996b9b1ed`. The console runs without networking
with only the station plugin enabled in [startup.txt](startup.txt).
[data.sha256](data.sha256) locks the release leap table (TAI−UTC 37 s),
nutation, DE405 and ancillary kernels. GMAT loads DE405 but no planetary
acceleration enters the Earth-centred force model. Two cached linux/amd64
runs under emulation on arm64 took 7.37 and 6.83 s and produced identical
[reports](states.txt). The offline comparison took 102 ms. Building the
FK5 rotation including linear interpolation took about 12 µs per evaluation
in four batches of 10,000 epochs.

[render.py](render.py) reads the byte-matched properties and eleven daily
finals2000A records. It renders [mission.script](mission.script), a C04-layout
[eop.dat](eop.dat) with Bulletin B x/y and UT1 and Bulletin A LOD, and
[mission.cof](mission.cof) with normalized C20 = −J2/√5, μ = 398600.4418
km³/s² and radius 6378.1363 km. The generator compares all three files
before running. The .cof header supplies gravity μ and radius.
The WGS-84 Earth.EquatorialRadius and Earth.Flattening settings affect only
the station here. Restoring GMAT's default shape moved the equatorial station
by 0.7 m and left both spacecraft state series byte-identical.

The 17-digit report gives TAI modified Julian days (JD − 2430000), MJ2000Eq
and EarthFixed position and velocity in km and km/s, then station-centred
south, east and zenith in km. At this equatorial site south equals minus
EarthFixed Z. Elevation is asin(zenith/range). The largest grid deviation
was 0.6864 µs. Allow 1 µs (about 3.2 date ulps) and use the nominal grid
without correcting states. The maximum matched in-track error was 0.26 µm.

With PrinceDormand78, RSSStep, initial 10 s, minimum 0 and maximum 30 s,
accuracy 1e-11, 1e-13 and 1e-14 gave peak position changes of 2.29, 22.25
and 5.02 mm from a fixed 5 s control. At 1e-13 the reported grid drifted
4.03 µs. Instead use ErrorControl None with steps dividing 300 s exactly.
Steps of 30, 15 and 10 s changed position by 0.58, 0.50 and 0.16 µm from
the control. The retained 10 s step changed velocity by 0.15 nm/s.

See the R2026a sources for [gravity](https://github.com/nasa/GMAT/blob/R2026a/src/base/forcemodel/GravityField.cpp),
[Earth axes](https://github.com/nasa/GMAT/blob/R2026a/src/base/coordsystem/BodyFixedAxes.cpp),
[EOP interpolation](https://github.com/nasa/GMAT/blob/R2026a/src/gmatutil/util/EopFile.cpp)
and [time reporting](https://github.com/nasa/GMAT/blob/R2026a/src/base/parameter/TimeData.cpp).
From `packages/orbital_artifact` run `mix orbital.dataset.seal --check /absolute/bundle/path`.
After intentional changes review the members and pins, reseal without
`--check` and update the standard suites index.
