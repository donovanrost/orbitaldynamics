"""Independent high-precision references, mpmath 1.3.0. Run after cara.py."""
import json
from pathlib import Path
import mpmath as mp

mp.mp.dps = 65
out = Path(__file__).resolve().parents[1] / "test/fixtures"
pi = mp.pi


def disc(x, z, sx, sz, r):
    # Conditional integration along the major axis using tanh-sinh quadrature.
    # Split where chord endpoints cross one of the minor-axis density contours.
    if r == 0:
        return mp.mpf(0)
    pts = [-pi/2, mp.mpf(0), pi/2]
    for k in [-32, -16, -8, -4, 0, 4, 8, 16, 32]:
        h = abs(z + k*sz)
        if h < r:
            pts.extend([mp.acos(h/r), -mp.acos(h/r)])
        horizontal = (k*sx-x)/r
        if abs(horizontal) < 1:
            pts.append(mp.asin(horizontal))

    def density(t):
        h = r*mp.cos(t)
        u = (x+r*mp.sin(t))/sx
        mass = (mp.erfc((z-h)/(mp.sqrt(2)*sz))-mp.erfc((z+h)/(mp.sqrt(2)*sz)))/2
        return h * mp.exp(-u*u/2)*mass/(mp.sqrt(2*pi)*sx)
    return mp.quad(density, sorted(set(pts)))


def projected(row):
    p, s = [row[k] for k in ("primary", "secondary")]
    dr, dv = [mp.matrix(p[k])-mp.matrix(s[k]) for k in ("position", "velocity")]
    v = dv/mp.norm(dv)
    # Independent basis: projected miss is the first axis.
    miss = dr - v*mp.fdot(v, dr)
    u = miss/mp.norm(miss)
    w = mp.matrix([u[1]*v[2]-u[2]*v[1], u[2]*v[0]-u[0]*v[2], u[0]*v[1]-u[1]*v[0]])
    basis = mp.matrix([list(u), list(w)])
    values, axes = mp.eigsy(basis*(mp.matrix(p["covariance"])+mp.matrix(s["covariance"]))*basis.T)
    m = axes.T*basis*dr
    return abs(m[1]), abs(m[0]), mp.sqrt(values[1]), mp.sqrt(values[0])


omitron = []
for row in json.loads((out/"cara/omitron.json").read_text(), parse_float=mp.mpf)[:2]:
    args = projected(row)
    omitron.append([float(disc(*args, r)) for r in row["radii_km"]])

# Isotropic noncentral cases integrate the angular density analytically (I0).
stress = []
for x, r in [(0, 1e-4), (0, 12), (37, 0.1), (2, 2)]:
    x, r = map(mp.mpf, (x, r))
    # Factor out the tail before numerical integration.
    pc = mp.exp(-x*x/2)*mp.quad(lambda t: t*mp.exp(-t*t/2)*mp.besseli(0, x*t), [0,r])
    stress.append(dict(args=list(map(float,[x,0,1,1,r])), pc=float(pc)))
# A centered elliptical Gaussian has a closed radial integral in polar coordinates
# after standardization. Resolve the narrow angular boundary near the minor axis.
for sx,sz,r in [(1000000,1,1000),(100,1,2),(2,1,0.01)]:
    def angular(t):
        width = (sx*mp.cos(t))**2+(sz*mp.sin(t))**2
        return -mp.expm1(-r*r/(2*width))
    nodes = [0]+[pi/2-mp.mpf(10)**(-k) for k in range(8)]+[pi/2]
    pc = 2/pi*mp.quad(angular, sorted(nodes))
    stress.append(dict(args=[0,0,sx,sz,r], pc=float(pc)))
(out/"golden.json").write_text(json.dumps(dict(omitron=omitron,stress=stress),indent=2)+"\n")
