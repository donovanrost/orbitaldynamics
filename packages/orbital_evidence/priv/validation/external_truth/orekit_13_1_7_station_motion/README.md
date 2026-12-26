# Station displacement reference

Run `./generate.sh` with Docker, then from orbital_artifact run
`mix orbital.dataset.seal --check /absolute/path/to/this/directory`.
The pinned Maven image uses the adjacent EOP baseline's dependency lock
and finals file, the astro HARDISP fixture and a digest-checked Orekit
test table. Inputs are offline during tests.

MotionReference evaluates twelve ITRF examples on 2024-04-12, with
latitudes −67° through +68° and two BLQ spectra applied to the same
synthetic sites. Times are TT and UT1 seconds since their respective
J2000 noons. All Cartesian vectors are metres. The fixed Sun and Moon
are from DEHANTTIDEINEL case A. The plate starts at J2000 TT with
(12, −21, 3) mm per Julian year.

The stock IERS 2010 model uses different mass ratios, fundamental angles
and +0.07 mm for P1. The second comparison adopts the argument and
diurnal table substitutions in
[Orekit's displacement test](https://github.com/CS-SI/Orekit/blob/13.1.7/src/test/java/org/orekit/models/earth/displacement/TidalDisplacementTest.java).
The maximum vector differences are 63 µm stock and below 1 nm with
the substitutions (limits 160 µm and 10 nm). Ocean loading differs by
up to 14.4 µm (limit 20 µm) with different hour angles and interpolation.
Plate motion agrees within 1 nm. These checks isolate displacement
physics from ephemeris and frame transformations.
