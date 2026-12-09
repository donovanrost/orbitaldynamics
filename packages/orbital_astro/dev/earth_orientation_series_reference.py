"""Regenerate the leap-day interpolation and CIO reference using PyERFA."""
from fractions import Fraction as F
import json
from pathlib import Path

import erfa

directory = Path(__file__).resolve().parents[1] / "test/fixtures/earth_orientation"
lines = (directory / "leap.txt").read_text().splitlines()[1:5]
mjd = 57753
utc = 43200
days = [int(float(line[7:15])) for line in lines]
offsets = [36 if day <= mjd else 37 for day in days]
knots = [86400 * (day - mjd) + offset for day, offset in zip(days, offsets)]
query = utc + 36


def interpolate(start, stop, offsets=None):
    values = [F(line[start:stop]) for line in lines]
    if offsets:
        values = [v - offset for v, offset in zip(values, offsets)]
    result = F(0)
    for i, knot in enumerate(knots):
        weight = F(1)
        for other in knots:
            if other != knot:
                weight *= F(query - other, knot - other)
        result += values[i] * weight
    return float(result)


dut = 36 + interpolate(58, 68, offsets)
xp, yp = interpolate(18, 27), interpolate(37, 46)
dx, dy = interpolate(97, 106), interpolate(116, 125)
tt = (2400000.5 + mjd, (query + 32.184) / 86400)
x, y, s = erfa.xys06a(*tt)
q = erfa.c2ixys(x + dx * erfa.DMAS2R, y + dy * erfa.DMAS2R, s)
w = erfa.pom00(xp * erfa.DAS2R, yp * erfa.DAS2R, erfa.sp00(*tt))
era = erfa.era00(2400000.5 + mjd, (utc + dut) / 86400)
position = erfa.c2tcio(q, era, w) @ [7000, -500, 1100]
result = dict(ut1_utc_s=dut, xp_arcsec=xp, yp_arcsec=yp, dx_mas=dx, dy_mas=dy,
              position_km=position.tolist(), erfa=erfa.version.erfa_version)
(directory / "reference.json").write_text(json.dumps(result, indent=2) + "\n")

# The four-point midpoint weights on the uniform 2024 TAI grid are (-1, 9, 9, -1)/16.
year = (directory / "observed_2024.txt").read_text().splitlines()
for label, start, stop in [("DUT1 seconds", 58, 68), ("xp arcsec", 18, 27), ("yp arcsec", 37, 46)]:
    values = [F(line[start:stop]) for line in year]
    deviations = []
    for a, b, c, d in zip(values, values[1:], values[2:], values[3:]):
        cubic = (-a + 9*b + 9*c - d) / 16
        deviations.append(abs(cubic - (b+c)/2))
    print(label, "maximum midpoint cubic-linear difference", float(max(deviations)))
