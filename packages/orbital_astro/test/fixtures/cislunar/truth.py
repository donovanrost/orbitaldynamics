"""Run with the directory containing the unmodified NAIF kernels as argument."""
import csv
import hashlib
from pathlib import Path
import sys
import erfa
import numpy as np
import spiceypy as sp
from scipy.integrate import solve_ivp
from scipy.optimize import brentq

here = Path(__file__).resolve().parent
source = Path(sys.argv[1])
pa = source / "moon_pa_de440_200625.bpc"
for path in [pa, source / "moon_de440_250416.tf", source / "pck00011.tpc",
             source / "gm_de440.tpc", source / "de440s.bsp"]:
    print(path.name, hashlib.sha256(path.read_bytes()).hexdigest())
    sp.furnsh(str(path))

sp.lmpool("""
FRAME_EM_ROT = 1599000
FRAME_1599000_NAME = 'EM_ROT'
FRAME_1599000_CLASS = 5
FRAME_1599000_CLASS_ID = 1599000
FRAME_1599000_CENTER = 3
FRAME_1599000_RELATIVE = 'J2000'
FRAME_1599000_DEF_STYLE = 'PARAMETERIZED'
FRAME_1599000_FAMILY = 'TWO-VECTOR'
FRAME_1599000_PRI_AXIS = 'X'
FRAME_1599000_PRI_VECTOR_DEF = 'OBSERVER_TARGET_POSITION'
FRAME_1599000_PRI_OBSERVER = 'EARTH'
FRAME_1599000_PRI_TARGET = 'MOON'
FRAME_1599000_PRI_ABCORR = 'NONE'
FRAME_1599000_SEC_AXIS = 'Y'
FRAME_1599000_SEC_VECTOR_DEF = 'OBSERVER_TARGET_VELOCITY'
FRAME_1599000_SEC_OBSERVER = 'EARTH'
FRAME_1599000_SEC_TARGET = 'MOON'
FRAME_1599000_SEC_ABCORR = 'NONE'
FRAME_1599000_SEC_FRAME = 'J2000'
""".strip().splitlines())


def write(name, rows):
    with (here / (name + ".csv")).open("w", newline="") as f:
        csv.writer(f, lineterminator="\n").writerows(rows)


def orientation(t, name):
    m = sp.sxform("J2000", name, t)
    skew = m[:3, :3] @ m[3:, :3].T
    return [t, *m[:3, :3].flat, skew[2, 1], skew[0, 2], skew[1, 0]]


epochs = [-43200., 1609761600., 820500000.25, *np.linspace(0, 1609500000, 65)]
epochs += [i*691200.-43200.+delta for i in [1, 1120, 2300] for delta in [-.001, 0, .001]]
for name in ["MOON_PA", "MOON_ME", "IAU_MOON"]:
    write(name, (orientation(t, name) for t in epochs))

# Check the entire extracted grid against the original before using the excerpt.
times = np.arange(-43200., 1609761601., 345600.)
parent = [sp.sxform("J2000", "MOON_PA", t) for t in times]
sp.unload(str(pa))
sp.furnsh(str(here.parents[2] / "priv/lunar/lunar-pa-2000-2050.bpc"))
errors = [np.max(abs(sp.sxform("J2000", "MOON_PA", t)-m)) for t, m in zip(times, parent)]
print("excerpt max differences", max(errors[:-1]), errors[-1])
assert max(errors[:-1]) == 0 and errors[-1] < 1e-11
diff = [sp.raxisa(sp.pxform("MOON_ME", "IAU_MOON", t))[1]*1737400 for t in times]
print("ME vs IAU surface m mean/max", np.mean(diff), max(diff))

start = 820500000.
grid = np.linspace(start, start+300*86400., 55)
write("synodic", (orientation(t, "EM_ROT") for t in grid))
bias = erfa.bp06(2451545., 0.)[0]
write("centres", ([t, k, *sp.spkgeo(k, t, "J2000", 399)[0]]
                  for t in grid for k in [301, 3, 10, 0]))
write("bias", [bias.flatten()])


def gm(id):
    return sp.bodvcd(id, "GM", 1)[1][0]


def gravity(r):
    return r / np.linalg.norm(r)**3


def rhs(dt, pv):
    r = pv[:3]
    a = -gm(301)*gravity(r)
    for k in [399, 10]:
        q = bias @ sp.spkgeo(k, start+dt, "J2000", 301)[0][:3]
        a += gm(k)*(gravity(q-r)-gravity(q))
    return np.r_[pv[3:], a]


for name, radius, days in [("low", 1900., 1), ("high", 18000., 7)]:
    initial = [radius, 0., 0., 0., 0., np.sqrt(gm(301)/radius)]
    ts = np.linspace(0, days*86400., 25)
    solutions = []
    for tol in [3e-13, 2.3e-14]:
        sol = solve_ivp(rhs, (0, ts[-1]), initial, method="DOP853",
                        t_eval=ts, rtol=tol, atol=tol*1e-3)
        assert sol.success
        solutions.append(sol.y.T)
    print(name, "convergence m", max(np.linalg.norm((solutions[0]-solutions[1])[:, :3], axis=1))*1000)
    write(name, ([t, *pv] for t, pv in zip(ts, solutions[1])))

up = sp.latrec(1., np.radians(30), np.radians(-85))
north = sp.vhat(np.array([0., 0., 1.])-up*up[2])
east = np.cross(north, up)


def look(dt):
    angle = dt*np.sqrt(gm(301)/1900**3)
    r = 1900*np.array([np.cos(angle), 0., np.sin(angle)])
    ray = sp.pxform("J2000", "MOON_ME", start+dt) @ r - 1737.4*up
    return [dt, *r, np.degrees(np.arctan2(east@ray, north@ray)) % 360,
            np.degrees(np.arcsin(up@sp.vhat(ray)))]


write("site", (look(t) for t in range(0, 14401, 180)))
els = [look(t)[-1] for t in range(14401)]
write("crossings", ([brentq(lambda u: look(u)[-1], i, i+1)] for i in range(14400)
                    if els[i]*els[i+1] < 0))
