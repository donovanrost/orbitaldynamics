"""Independent ITRF Sun and Moon states, km and km/s, at MJD 61345 UTC.

From orbital_astro:
uv run --offline --with pyerfa==2.0.1.5 --with jplephem==2.24 --with numpy==2.4.6 python dev/tide_bodies_reference.py
"""
from pathlib import Path

import erfa
import numpy as np
from jplephem.spk import SPK

fixtures = Path(__file__).resolve().parents[1] / "test/fixtures"
jd = 2400000.5 + 61345
# Bulletin A columns of b_end.txt. Use the daily observations directly,
# without subdaily corrections. Neighbour differences approximate pole rates.
lines = (fixtures / "earth_orientation/b_end.txt").read_text().splitlines()
assert float(lines[1][7:15]) == 61345
columns = [(18, 27), (37, 46), (58, 68), (79, 86), (97, 106), (116, 125)]
samples = np.array([[float(row[a:b]) for a, b in columns] for row in lines[:3]])
slope = (samples[2] - samples[0]) / (2 * erfa.DAYSEC)


def positions(kernel, seconds):
    xp, yp, _, _, dx, dy = samples[1] + seconds * slope
    dut1, lod_ms = samples[1, 2:4]
    ut = (seconds + dut1 - seconds * lod_ms / (1000 * erfa.DAYSEC)) / erfa.DAYSEC
    tt = (seconds + 69.184) / erfa.DAYSEC
    tdb = tt + erfa.dtdb(jd, tt, ut, 0, 0, 0) / erfa.DAYSEC
    x, y, s = erfa.xys06a(jd, tt)
    celestial = erfa.c2ixys(x + dx * erfa.DMAS2R, y + dy * erfa.DMAS2R, s)
    polar = erfa.pom00(xp * erfa.DAS2R, yp * erfa.DAS2R, erfa.sp00(jd, tt))
    rotation = erfa.c2tcio(celestial, erfa.era00(jd, ut), polar)
    earth = kernel[3, 399].compute(jd, tdb)
    sun = kernel[0, 10].compute(jd, tdb) - kernel[0, 3].compute(jd, tdb) - earth
    moon = kernel[3, 301].compute(jd, tdb) - earth
    return np.stack([rotation @ sun, rotation @ moon])


with SPK.open(str(fixtures / "ephemeris/de440s-excerpt.bsp")) as kernel:
    a, b, r, c, d = [positions(kernel, dt) for dt in (-10, -5, 0, 5, 10)]
    v = (a - 8 * b + 8 * c - d) / 60
    np.savetxt(fixtures / "station_motion/bodies.txt", np.hstack([r, v]), fmt="%.17e")
