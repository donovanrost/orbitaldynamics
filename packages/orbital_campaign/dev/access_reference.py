"""Independent WGS-84 elevation roots. See test/fixtures/orientation/README.md."""
import json
import math
from pathlib import Path
import sys

import erfa
import numpy as np

root = Path(__file__).resolve().parents[1]
fixtures = root / "test/fixtures/orientation"
daily = root.parent / "orbital_astro/priv/reference_data/finals2000A.daily"
bias = erfa.bp00(2451545.0, 0.0)[0].T


def reference(case, latitude, offset, duration=1800):
    epoch = case["epoch"]
    states = np.array(case["states"])
    path = daily if epoch else fixtures / "finals2000A.all"
    rows = {int(line[7:12]): line for line in path.read_text().splitlines()}
    # No leap in either span. Interpolate Bulletin B on the uniform TAI grid.
    day = 61330 if epoch else 51544
    values = np.array([[float(rows[i][a:b]) for a, b in
                        [(134, 144), (144, 154), (154, 165), (165, 175), (175, 185)]]
                       for i in range(day - 1, day + 3)])

    def rotation(t):
        tdb = (2451545.0, (epoch + t) / 86400)
        tt = erfa.tdbtt(*tdb, erfa.dtdb(*tdb, 0.0, 0.0, 0.0, 0.0))
        utc = erfa.taiutc(*erfa.tttai(*tt))
        u = (utc[0] - 2400000.5 - day) + utc[1]
        weights = [math.prod((u-j)/(i-j) for j in range(-1, 3) if j != i)
                   for i in range(-1, 3)]
        xp, yp, dut, dx, dy = weights @ values
        x, y, s = erfa.xys06a(*tt)
        q = erfa.c2ixys(x + dx * erfa.DMAS2R, y + dy * erfa.DMAS2R, s)
        w = erfa.pom00(xp * erfa.DAS2R, yp * erfa.DAS2R, erfa.sp00(*tt))
        era = erfa.era00(*erfa.utcut1(*utc, dut))
        return era, erfa.c2tcio(q, era, w) @ bias

    phase = rotation(0)[0]
    lon = 79.81 if duration == 600 else (offset - math.degrees(phase) + 180) % 360 - 180
    site = erfa.gd2gc(1, math.radians(lon), math.radians(latitude), 0) / 1000
    normal = erfa.s2c(math.radians(lon), math.radians(latitude))

    def margin(t, physical):
        i = min(int(t / 10), len(states)-2)
        f = t / 10 - i
        p, v = states[i].reshape(2, 3)
        q, w = states[i+1].reshape(2, 3)
        pos = p + f * (10*v + f*(3*(q-p) - 10*(2*v+w) + f*(2*(p-q) + 10*(v+w))))
        matrix = rotation(t)[1] if physical else erfa.rz(phase + 7.2921150e-5*t, np.eye(3))
        ray = matrix @ pos - site
        return ray @ normal / np.linalg.norm(ray) - math.sin(math.radians(5))

    def bounds(physical):
        visible = [margin(t, physical) >= 0 for t in range(duration+1)]
        roots = [0.0] if visible[0] else []
        for i, (a, b) in enumerate(zip(visible, visible[1:])):
            if a != b:
                lo, hi = i, i+1
                for _ in range(35):
                    mid = (lo + hi) / 2
                    if (margin(mid, physical) >= 0) == a:
                        lo = mid
                    else:
                        hi = mid
                roots.append(round((lo + hi) / 2, 8))
        assert len(roots) == 2 and not visible[-1]
        return roots

    return dict(epoch_s=epoch, velocity=case["velocity"], latitude=latitude, longitude=lon,
                duration_s=duration, physical_s=bounds(True), aligned_s=bounds(False))


cases = json.loads(Path(sys.argv[1]).read_text())
results = [reference(cases[0], 0, 0, 600)]
for case in cases:
    results.append(reference(case, 45, 43) if case["velocity"][2] else reference(case, 0, 35))
(fixtures / "access.json").write_text(json.dumps(results, indent=2) + "\n")
