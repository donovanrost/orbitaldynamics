# DE440t time verification

The Orbital Dynamics project maintainers extracted the TT−TDB segment over
2025-12-01 to 2027-01-01 TDB from [JPL DE440t](https://ssd.jpl.nasa.gov/ftp/eph/planets/bsp/de440t.bsp).
This derivative retains the original Chebyshev coefficients. The generator replaces the internal
name, comment and segment label for [redistribution](https://naif.jpl.nasa.gov/naif/rules.html).
The parent SHA-256 is recorded in dataset.json.

From this directory, with a local parent file, use Python 3.11 with jplephem 2.24, NumPy 2.4.6
and PyERFA 2.0.1.5. The generator writes a compact subset including both endpoints and all
record joins to reference.csv. Columns are TDB seconds from J2000, TT−TDB seconds,
d(TT−TDB)/dTDB in s/s (jplephem returns s/day), and ERFA geocentric TDB−TT seconds.

```sh
python -m jplephem excerpt --targets 1000000001 2025/12/01 2027/01/01 /path/de440t.bsp de440t-excerpt.bsp
python reference.py > /tmp/time-dense.csv
python reference.py /path/de440t.bsp > /tmp/time-full.csv
```

Run the independent comparisons from packages/orbital_astro.

```sh
mix run dev/time_ephemeris_accuracy.exs /tmp/time-dense.csv
DE440T_KERNEL=/path/de440t.bsp mix run dev/time_ephemeris_accuracy.exs /tmp/time-full.csv
```

Check regenerated members with `mix orbital.dataset.seal --check /absolute/bundle/path`
from packages/orbital_artifact.
