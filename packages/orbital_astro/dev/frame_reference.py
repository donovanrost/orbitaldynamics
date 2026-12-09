"""Regenerate the inertial/terrestrial interchange fixture using PyERFA 2.0.1.5."""
import json
from pathlib import Path

import erfa
import numpy as np

assert erfa.__version__ == "2.0.1.5" and erfa.version.erfa_version == "2.0.1"
assert np.__version__ == "2.4.6"

utc = 800_000_000
day, sec = divmod(utc, 86400)
jd = 2451545.0 + day
ut1 = (sec + 0.317) / 86400
tt = (sec + 69.184) / 86400
xp, yp = np.array([0.15, -0.27]) * erfa.DAS2R
dx, dy = np.array([0.22, -0.14]) * erfa.DMAS2R
rate = 7.292115146706979e-5 * (1 - 0.0013 / 86400)
r = np.array([6822.17, -931.65, 1321.57])
v = np.array([1.07, 6.55, -2.84])

def pair(r, v):
    return [r.tolist(), v.tolist()]

frames = {"gcrf": pair(r, v)}
for name, matrix in [
    ("eci_j2000", erfa.pmat06(2451545.0, 0)),
    ("mod", erfa.pmat06(jd, tt)),
    ("tod", erfa.pnm06a(jd, tt)),
]:
    frames[name] = pair(matrix @ r, matrix @ v)

x, y, s = erfa.xys06a(jd, tt)
q = erfa.c2ixys(x + dx, y + dy, s)
spin = erfa.rz(erfa.era00(jd, ut1), q.copy())
w = erfa.pom00(xp, yp, erfa.sp00(jd, tt))
omega = np.array([0, 0, rate])
pef = spin @ r
fixed = w @ pef
fixed_v = w @ (spin @ v - np.cross(omega, pef))
frames["itrf"] = pair(fixed, fixed_v)
w0 = erfa.pom00(xp, yp, 0.0)
gmst = erfa.rz(erfa.gmst82(jd, ut1), np.eye(3))
frames["teme"] = pair(gmst.T @ w0.T @ fixed,
                      gmst.T @ (w0.T @ fixed_v + np.cross(omega, w0.T @ fixed)))
frames["teme_to_itrf_matrix"] = (w0 @ gmst).tolist()
path = Path(__file__).resolve().parents[1] / "test/fixtures/frames.json"
path.write_text(json.dumps(frames, indent=2) + "\n")
