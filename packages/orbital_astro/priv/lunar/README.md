# Lunar principal axes

The Orbital Dynamics maintainers produced this derivative of the
[DE440 lunar orientation kernel](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/moon_pa_de440_200625.bpc)
under the [NAIF kernel redistribution rules](https://naif.jpl.nasa.gov/naif/rules.html).
Run `python3 excerpt.py /path/to/moon_pa_de440_200625.bpc` here. The script checks
the parent digest, copies complete 8-day Chebyshev records, changes the directory,
file name and authorship, and writes the following SHA-256 digest.

    341a65467c57c6e96024d478858b7a0348fe7786e0a0c4774e78363520f7600f

Select `:bundled` in `LunarOrientation.prepare/3` for calendar years 2000–2050
TDB (inclusive seconds −43200 through 1609761600 from J2000). The source is
class 31008 with ICRF base axes. The [lunar frame kernel](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/fk/satellites/moon_de440_250416.tf)
defines the fixed offset to class 31009, DE440 aligned to DE421 mean Earth.
The separate [IAU 2009 series](https://naif.jpl.nasa.gov/pub/naif/generic_kernels/pck/pck00011.tpc)
approximates mean Earth. Over the excerpt at four-day intervals, its rotation
difference times the mean radius averages 74.2 m and peaks at 151.1 m (rounded up).
The [verification generator](../../test/fixtures/cislunar/truth.py) checks the
excerpt against its parent at all record midpoints and boundaries. The final
endpoint uses the last retained polynomial instead of the following record.
