# Independent lunar checks

Run `python3 truth.py /path/to/kernels` with SpiceyPy 8.4, SciPy 1.18, NumPy 2.5,
PyERFA 2.0 and the original [NAIF generic kernels](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/)
listed below (pck, fk/satellites and spk/planets). Inputs are TDB seconds, so no
leap kernel is needed. Set LUNAR_PCK to the full binary orientation kernel for
additional local comparisons. Tests normally read only the generated tables.

    moon_pa_de440_200625.bpc 60cd55aa401ea2ea97360636f567554bfe4e37bb829f901b4460a455dfaf783f
    moon_de440_250416.tf a47c71e9c9f33796bdafb2c9d69a7ee447b6016ecad80f71cd6f3e479f9cf768
    pck00011.tpc 3dff7b1dbeceaa01f25467767d3fa25816051c85d162d1edf04acb310ee28bb1
    gm_de440.tpc 924ddf4fb9ead9fe8a1aa55780bcabde40b09d00065d58226e24b68d8092f140
    de440s.bsp c1c7feeab882263fc493a9d5a5b2ddd71b54826cdf65d8d17a76126b260a49f2

Rows contain TDB seconds and row-major passive matrices plus target-axis
angular velocity in rad/s, or body number and geometric state relative to Earth
in km and km/s. Bias is the ERFA ICRF to EME2000 matrix. Site rows use elapsed
seconds, lunar ICRF position and azimuth/elevation in degrees. Crossings are
elapsed seconds from a one-second scan with Brent refinement. Low and high
arcs give elapsed seconds and lunar EME2000 states. Independent SciPy runs
using CSPICE positions differed by at most 0.007 and 0.039 mm respectively.

The circular test uses the last row of the [JPL northern L1 halo family](https://ssd-api.jpl.nasa.gov/periodic_orbits.api?sys=earth-moon&family=halo&libr=1&branch=N)
(version 1.0, 5731 rows, Jacobi constant 3.17434351933012). Its characteristic
units define the circular model independently of the planetary kernel.

After regenerating, run `mix orbital.dataset.seal --check /absolute/bundle/path`
from `packages/orbital_artifact` to compare with the existing descriptor.
Only for an intentional change, review the differences, member list and input pins,
then rerun without `--check` and update the index and affected references.
