# Tidal geopotential reference

Run `./generate.sh` with Docker. From orbital_artifact run
`mix orbital.dataset.seal --check /absolute/path/to/this/directory`.
The generator shares the adjacent EOP baseline's dependency lock and
finals excerpt and reads the independent station-motion body vectors.
Tests use only the sealed files.

The generator calls the raw Orekit 13.1.7 SolidTidesField and
OceanTidesField providers in their package. Fixed ITRF Sun and Moon
positions isolate the physics. Only the last date corresponds to the
epoch of the actual vectors. The generator exports Orekit's own wobble
because its 2010 mean pole differs from the 2018 secular pole. UT1 is
exported explicitly even outside the short EOP excerpt. The ocean
file is synthetic and uses fully normalized units of 10⁻¹¹. Zonal sine
coefficients contribute nothing and are recorded as zero.

Each CSV row contains model, TT and UT1 seconds from J2000 noon, wobble
m1 and m2 in arcseconds, ITRF xyz in km, acceleration in km/s², Hessian
xx xy xz yy yz zz in s⁻² and normalized C,S pairs in increasing degree
then order from degree two through three (ocean) or four (others).
The Hessian is the analytic Holmes–Featherstone result. Over 24 cases
the largest absolute component differences were 2.30 × 10⁻²¹ in the
coefficients, 9.16 × 10⁻²³ km/s² and 5.36 × 10⁻²⁶ s⁻².
