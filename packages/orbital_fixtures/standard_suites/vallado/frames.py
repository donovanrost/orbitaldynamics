"""Generate end-to-end reference states with PyERFA 2.0.1.5 from printed Vallado rows."""
import json
import re
from datetime import datetime, timedelta
from pathlib import Path
import erfa
import numpy as np

assert erfa.__version__ == "2.0.1.5" and erfa.version.erfa_version == "2.0.1"
assert np.__version__ == "2.4.6"

def terrestrial_rate(jd, tt, ut1, lod):
    """Richardson derivative of ERFA's full position rotation, fixed pole offsets."""
    def rotation(dt):
        time = tt + dt / 86400
        x, y, s = erfa.xys06a(jd, time)
        q = erfa.c2ixys(x + dx, y + dy, s)
        era = erfa.era00(jd, ut1 + dt * (1 - lod / 86400) / 86400)
        return erfa.c2tcio(q, era, erfa.pom00(xp, yp, erfa.sp00(jd, time)))

    def difference(h):
        return (rotation(h) - rotation(-h)) / (2 * h)

    return (4 * difference(20) - difference(40)) / 3


root = Path(__file__).resolve().parent
fixtures = root
blocks = re.split(r"^\s*\d+ xx\s*$", (fixtures/"tcppver.out").read_text(), flags=re.M)[1:]
lines = [s for s in (fixtures/"SGP4-VER.TLE").read_text().splitlines() if s.startswith("1 ")]
eop = dict(ut1_utc_s=0.317, xp_arcsec=0.15, yp_arcsec=-0.27, dx_mas=0.22, dy_mas=-0.14, lod_s=0.0013)
xp,yp=np.array([eop["xp_arcsec"],eop["yp_arcsec"]])*erfa.DAS2R
dx,dy=np.array([eop["dx_mas"],eop["dy_mas"]])*erfa.DMAS2R
omega=np.array([0.,0.,7.292115146706979e-5*(1-eop["lod_s"]/86400)])
out=[]
for idx in (0,1,3):
    token=lines[idx][18:32]
    yy=int(token[:2])
    epoch=datetime(1900+yy if yy>=57 else 2000+yy,1,1)+timedelta(days=float(token[2:])-1)
    for line in blocks[idx].splitlines()[1:4]:
        t,*pv=map(float,line.split()[:7])
        instant=epoch+timedelta(minutes=t)
        dt=(instant-datetime(2000,1,1,12)).total_seconds()
        day,sec=divmod(dt,86400)
        jd=2451545.+day
        ut1=(sec+eop["ut1_utc_s"])/86400
        tt=(sec+erfa.dat(instant.year,instant.month,instant.day,0)+32.184)/86400
        gmst=erfa.rz(erfa.gmst82(jd,ut1),np.eye(3))
        r=gmst@pv[:3]; v=gmst@pv[3:]-np.cross(omega,r)
        w0=erfa.pom00(xp,yp,0.)
        rf=w0@r; vf=w0@v
        x,y,s=erfa.xys06a(jd,tt)
        spin=erfa.rz(erfa.era00(jd,ut1),erfa.c2ixys(x+dx,y+dy,s))
        w=erfa.pom00(xp,yp,erfa.sp00(jd,tt))
        rg=spin.T@(w.T@rf)
        vg = spin.T @ w.T @ vf + terrestrial_rate(jd, tt, ut1, eop["lod_s"]).T @ rf
        out.append(dict(index=idx,minutes=t,itrf=[*rf,*vf],gcrf=[*rg,*vg]))
(root/"frames.json").write_text(json.dumps(dict(eop=eop,rows=out),indent=2)+'\n')
