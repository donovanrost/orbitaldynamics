"""Offline geodetic samples. Positions and heights in km, input angles in degrees."""
import json
import math
from pathlib import Path

import erfa
from mpmath import mp

mp.dps = 60
latitudes = [0, 1e-12, 1e-6, 15, 30, 45, 60, 75, 89.9, 89.999999, 89.999999999, 90]
latitudes = [-v for v in latitudes[:0:-1]] + latitudes
longitudes = [-180, -179.999999, -73.25, 0, 37, 179.999999, 180]
shapes = {
    "sphere": (6371.0, 0.0),
    "wgs84": (6378.137, 1 / 298.257223563),
    "grs80": (6378.137, 1 / 298.257222101),
    "wgs72": (6378.135, 1 / 298.26),
    "custom": (6378.136, 0.0033528),
    "oblate": (71492.0, 0.0649),
    "flat": (6378.137, 0.3),
}
erfa_ids = {"wgs84": 1, "grs80": 2, "wgs72": 3}


def sample(a, f, lat, lon, h, code):
    a, f = mp.mpf(a), mp.mpf(f)
    k2 = (1 - f)**2
    assert h > -a * k2
    phi, lam = mp.radians(lat), mp.radians(lon)
    s, c = mp.sin(phi), mp.cos(phi)
    n = a / mp.sqrt(c*c + k2*s*s)
    p = (n + h) * c
    x = float(p * mp.cos(lam))
    y = float(p * mp.sin(lam)) if abs(lon) != 180 else 0.0
    z = float((n*k2 + h) * s)
    if abs(lat) == 90:
        x = y = 0.0
        inverse = [float(phi), 0.0, float(abs(mp.mpf(z)) - a*(1-f))]
    else:
        # Solve the tangent projection for the rounded Cartesian input.
        p = mp.hypot(x, y)

        def tangent(t):
            s, c = mp.sin(t), mp.cos(t)
            return p*s - z*c - a*(1-k2)*s*c/mp.sqrt(c*c + k2*s*s)

        t = mp.findroot(tangent, phi, solver="newton")
        assert abs(t - phi) < mp.mpf("1e-12")
        s, c = mp.sin(t), mp.cos(t)
        height = p*c + z*s - a*mp.sqrt(c*c + k2*s*s)
        inverse = [float(t), float(mp.atan2(y, x)), float(height)]
    row = [[x, y, z], inverse]
    if code:
        row.append((erfa.gd2gc(code, math.radians(lon), math.radians(lat), h*1000)/1000).tolist())
    return row


def regions():
    for name, (a, f) in shapes.items():
        limit = a*(1-f)**2
        bands = {
            "interior": [-0.99*limit, max(-6200, -0.97*limit) if f == 0.3 else -6200, -1000],
            "orbit": [-100, -1, 0, 1, 100, 500, 2000, 20000, 35786],
            "distant": [384400, 100000000],
        }
        for band, heights in bands.items():
            rows = [sample(a, f, lat, longitudes[i % len(longitudes)], h, erfa_ids.get(name))
                    for i, (h, lat) in enumerate((h, lat) for h in heights for lat in latitudes)]
            yield dict(shape=name, a_km=a, f=f, band=band, heights_km=heights,
                       latitudes_deg=latitudes, longitudes_deg=longitudes, rows=rows)


Path(__file__).with_name("grid.json").write_text(json.dumps(list(regions()), separators=(",", ":")) + "\n")
