"""Regenerate with CPython 3.15.2, standard library only. Distances in km."""
import csv
from math import acos, asin, atan2, cos, degrees, dist, hypot, radians, sin, sqrt
from pathlib import Path

a = 6378.137
b = a * (1 - 1 / 298.257223563)
e2 = 1 - (b/a)**2
pixel = 0.0000055 / 0.58


def dot(x, y):
    return sum(i*j for i, j in zip(x, y))


def move(x, t, y):
    return tuple(i+t*j for i, j in zip(x, y))


def hit(p, ray):
    # Transform the ellipsoid to a unit sphere before solving the quadratic.
    pos = [x/r for x, r in zip(p, (a, a, b))]
    vec = [x/r for x, r in zip(ray, (a, a, b))]
    u, v, w = dot(vec, vec), dot(pos, vec), dot(pos, pos)-1
    return move(p, (-v-sqrt(v*v-u*w))/u, ray)


def sample(lat, lon, elevation):
    phi, lam, el = map(radians, (lat, lon, elevation))
    up = (cos(phi)*cos(lam), cos(phi)*sin(lam), sin(phi))
    north = (-sin(phi)*cos(lam), -sin(phi)*sin(lam), cos(phi))
    east = (-sin(lam), cos(lam), 0)
    n = a/sqrt(1-e2*sin(phi)**2)
    site = (n*up[0], n*up[1], n*(1-e2)*up[2])
    ray = move(tuple(-sin(el)*x for x in up), -cos(el), north)
    along = move(tuple(cos(el)*x for x in up), -sin(el), north)
    length = 500/sin(el)
    pos = move(site, -length, ray)
    nadir = degrees(acos(-dot(pos, ray)/hypot(*pos)))
    x, y, z = pos
    t = atan2(z*a, hypot(x, y)*b)
    for _ in range(10):
        t = atan2(z+e2*a*sin(t)/sqrt(1-e2*sin(t)**2), hypot(x, y))
    normal = (cos(t)*cos(lam), cos(t)*sin(lam), sin(t))
    geodetic = degrees(acos(min(1, -dot(normal, ray))))
    sun = degrees(asin(up[0]))

    def point(i, j):
        return hit(pos, move(move(ray, pixel*i, east), pixel*j, along))

    dx = dist(point(-0.5, 0), point(0.5, 0))*1000
    dy = dist(point(0, -0.5), point(0, 0.5))*1000
    edges = [point(i, j) for i in (-2048, 0, 2048) for j in (-1536, 0, 1536) if i or j]
    return [lat, lon, *pos, elevation, length, nadir, geodetic, sun, dx, dy,
            dist(edges[1], edges[6]), min(dist(site, q) for q in edges),
            *(dist(site, q) for q in edges)]


with Path(__file__).with_suffix(".csv").open("w", newline="") as out:
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow("lat lon x y z elevation range nadir geodetic sun cross_m along_m width_km nearest_km nw w sw n s ne e se".split())
    for site in [(0, 0), (45, 25), (-55, 179.9)]:
        for angle in (90, 75, 60, 45, 30):
            writer.writerow([float(x) for x in sample(*site, angle)])
