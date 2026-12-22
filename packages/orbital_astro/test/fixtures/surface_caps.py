"""Offline oracle. Run python3 surface_caps.py with geographiclib==2.1."""
import csv
import math
from pathlib import Path

from geographiclib.geodesic import Geodesic

earth = Geodesic.WGS84
a = earth.a / 1000
b = a * (1 - earth.f)


def point(lat, lon):
    phi, lam = map(math.radians, (lat, lon))
    beta = math.atan2(b * math.sin(phi), a * math.cos(phi))
    return (a * math.cos(beta) * math.cos(lam),
            a * math.cos(beta) * math.sin(lam), b * math.sin(beta))


def scaled(p):
    return (p[0] / a, p[1] / a, p[2] / b)


centers = [(0, 180), (45, 0), (80, 0), (90, 0), (-90, 0),
           (89.999, -180), (-89.999, 180), (-45, 179.99)]
with Path(__file__).with_suffix(".csv").open("w", newline="") as out:
    rows = csv.writer(out, lineterminator="\n")
    rows.writerow(["lat", "lon", "km", "edge_lat", "edge_lon"])
    for radius in (1, 25, 500, 2000):
        slack = []
        for lat, lon in centers:
            c = point(lat, lon)
            for i in range(16):
                edge = earth.Direct(lat, lon, 22.5 * i, radius * 1000)
                y, x = edge["lat2"], edge["lon2"]
                assert abs(earth.Inverse(lat, lon, y, x)["s12"] - radius * 1000) < 1e-6
                p = point(y, x)
                angle = 2 * math.asin(math.dist(scaled(c), scaled(p)) / 2)
                assert angle <= radius / b + 1e-14
                slack.append(radius - math.dist(c, p))
                if i in (3, 8):
                    rows.writerow([lat, lon, radius, y, x])
        assert min(slack) >= -1e-10
        print(radius, "km, max chord slack (m)", 1000 * max(slack))

for lat in (0, 45, 80, 90):
    phi = math.radians(lat)
    old = (6378.1363 * math.cos(phi), 0, 6378.1363 * math.sin(phi))
    intercept = math.degrees(math.atan2(old[2] * a**2, old[0] * b**2))
    print(lat, "surface (m)", earth.Inverse(lat, 0, intercept, 0)["s12"],
          "3D (km)", math.dist(old, point(lat, 0)))
