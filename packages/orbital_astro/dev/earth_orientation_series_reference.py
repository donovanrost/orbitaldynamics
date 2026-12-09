"""Regenerate the leap-day interpolation and CIO reference using PyERFA."""
from fractions import Fraction as F
import json
from pathlib import Path

import erfa

directory = Path(__file__).resolve().parents[1] / "test/fixtures/earth_orientation"
def reference(excerpt, day, seconds, indices):
    rows = (directory / (excerpt + ".txt")).read_text().splitlines()
    records = {int(F(row[7:15])): row for row in rows}
    leap = lambda mjd: 36 if mjd < 57754 else 37
    knots = [86400 * i + leap(day + i) for i in indices]
    query = seconds + leap(day)

    def interpolate(start, end, continuous=False):
        total = F(0)
        for i, knot in zip(indices, knots):
            value = F(records[day + i][start:end])
            if continuous:
                value -= leap(day + i)
            for other in knots:
                if knot != other:
                    value *= F(query - other, knot - other)
            total += value
        return float(total)

    dut = leap(day) + interpolate(58, 68, True)
    xp, yp = interpolate(18, 27), interpolate(37, 46)
    result = dict(excerpt=excerpt, mjd=day, seconds=seconds, ut1_utc_s=dut,
                  xp_arcsec=xp, yp_arcsec=yp, stencil="linear" if len(indices) == 2 else "cubic")
    if len(indices) == 4:
        dx, dy = interpolate(97, 106), interpolate(116, 125)
        tt = (2400000.5 + day, (query + 32.184) / 86400)
        x, y, s = erfa.xys06a(*tt)
        q = erfa.c2ixys(x + dx * erfa.DMAS2R, y + dy * erfa.DMAS2R, s)
        w = erfa.pom00(xp * erfa.DAS2R, yp * erfa.DAS2R, erfa.sp00(*tt))
        era = erfa.era00(2400000.5 + day, (seconds + dut) / 86400)
        position = erfa.c2tcio(q, era, w) @ [7000, -500, 1100]
        result.update(dx_mas=dx, dy_mas=dy, position_km=position.tolist())
    return result


cubic = [-1, 0, 1, 2]
cases = [reference("leap", 57753, t, cubic) for t in [43200, 25920]]
cases += [reference("observed_2024", 60415, 31987, cubic),
          reference("observed_2024", 60310, 21876, [0, 1]),
          reference("prediction", 61377, 31875, [0, 1])]
(directory / "reference.json").write_text(json.dumps(cases, indent=2) + "\n")

# The four-point midpoint weights on the uniform 2024 TAI grid are (-1, 9, 9, -1)/16.
year = (directory / "observed_2024.txt").read_text().splitlines()
for label, start, stop in [("DUT1 seconds", 58, 68), ("xp arcsec", 18, 27), ("yp arcsec", 37, 46)]:
    values = [F(line[start:stop]) for line in year]
    deviations = []
    for a, b, c, d in zip(values, values[1:], values[2:], values[3:]):
        cubic = (-a + 9*b + 9*c - d) / 16
        deviations.append(abs(cubic - (b+c)/2))
    print(label, "maximum midpoint cubic-linear difference", float(max(deviations)))
