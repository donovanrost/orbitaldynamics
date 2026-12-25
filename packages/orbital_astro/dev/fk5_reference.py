"""Offline FK5 truth. Pass a directory containing the public Vallado datalib/nut80.dat.

uv run --with pyerfa==2.0.1.5 --with valladopy==0.4.1 python dev/fk5_reference.py /path/to/datalib
The accompanying finals1980.txt is MJD 53099–53103 from
https://maia.usno.navy.mil/ser7/finals.all with trailing blanks removed.
"""
import json
import sys
from pathlib import Path

import erfa as e
import numpy as np
from valladopy.astro.time import data, frame_conversions as fc

assert e.__version__ == "2.0.1.5"
table = data.iau80in(Path(sys.argv[1]))
jd = 2451545.0
r = np.array([-1033.479383, 7901.2952754, 6380.3565958])
v = np.array([-3.225636520, -2.872451450, 5.531924446])
xp, yp, dp, de = np.array([-.140682, .333309, -.052195, -.003875]) * e.DAS2R
lod, dut = .0015563, -.4399619
w = e.pom00(xp, yp, 0)


def angles(day):
    args = jd, day
    return dict(day=day, p=e.pmat76(*args).tolist(), n=list(e.nut80(*args)),
                eps=e.obl80(*args), pn=e.pnm80(*args).tolist(), gmst=e.gmst82(*args),
                ee=e.eqeq94(*args), gst=e.gst94(*args))


def state(day, offset, corrected):
    tt = day + (offset + 32.184) / 86400
    ut = day + dut / 86400
    psi, eps = (dp, de) if corrected else (0, 0)
    args = r, v, np.zeros(3)
    common = (*args, tt / 36525, jd + ut, lod, xp, yp, psi, eps, table)
    vallado = [fc.ecef2pef(*args, xp, yp, tt / 36525), fc.ecef2tod(*common),
               fc.ecef2mod(*common), fc.ecef2eci(*common)]

    def matrices(dt):
        t = jd, tt + dt / 86400
        # Keep the sub-day part small when differencing sidereal time.
        u = jd + np.floor(ut), (ut - np.floor(ut)) + dt * (1 - lod / 86400) / 86400
        a, b = e.nut80(*t)
        mean = e.obl80(*t)
        gast = e.gmst82(*u) + e.eqeq94(*t) + psi * np.cos(mean)
        tod = (w @ e.rz(gast, np.eye(3))).T
        mod = e.numat(mean, a + psi, b + eps).T @ tod
        return np.array([w.T, tod, mod, e.pmat76(*t).T @ mod])

    def derivative(h):
        return (matrices(h) - matrices(-h)) / (2 * h)

    m = matrices(0)
    rate = (4 * derivative(20) - derivative(40)) / 3
    return dict(utc=day * 86400, corrected=corrected, position=(m @ r).tolist(),
                velocity=(m @ v + rate @ r).tolist(),
                vallado=[[p.tolist(), u.tolist()] for p, u, _ in vallado])


def sidereal(utc):
    day, seconds = divmod(utc, 86400)
    tt = e.taitt(*e.utctai(jd + day, seconds / 86400))
    ut = jd + day, (seconds + dut) / 86400
    # gst94 uses UT1 for both arguments. Replace its EE with the historical TT value.
    ee = e.eqeq94(*tt) if utc >= switch else e.nut80(*tt)[0] * np.cos(e.obl80(*tt))
    return dict(utc=utc, gast=e.gst94(*ut) - e.eqeq94(*ut) + ee)


switch = int((e.cal2jd(1997, 2, 27)[1] - 51544.5) * 86400)
example = 53101 - 51544.5 + (7 * 3600 + 51 * 60 + 28.386009) / 86400
truth = dict(sidereal=[sidereal(s) for s in [-2000 * 86400, switch - 1, switch, switch + 1]],
             angles=[angles(d) for d in [-7305, -2000, 0, 1560.25, 8000, 18263]],
             states=[state(d, offset, c) for d, offset in [(example, 32), (3000.25, 33),
                                                           (8000.5, 37)] for c in (True, False)])
(Path(__file__).parent.parent / "test/fixtures/fk5/reference.json").write_text(
    json.dumps(truth, indent=2) + "\n")
