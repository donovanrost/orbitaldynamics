"""Independent finite-disc maxima. Requires mpmath, 50 decimal digits."""
import json
from pathlib import Path
import mpmath as mp

mp.mp.dps = 50


def maximum(x,z,sx,sz,r):
    d = mp.hypot(x,z)
    if d <= r:
        return 0, 1 if d < r else 0.5
    # Derivative from the outward Gaussian flux on the circle. For an
    # isotropic covariance the angular integral reduces to a Bessel ratio.
    def flux(k):
        if sx == sz:
            h = d*r/(k*sx)**2
            return d*mp.besseli(1,h)/mp.besseli(0,h)-r
        def density(t):
            c,s = mp.cos(t),mp.sin(t)
            q = ((r*c-x)/sx)**2+((r*s-z)/sz)**2
            return (x*c+z*s-r)*mp.exp(-q/(2*k*k))
        return mp.quad(density,[0,mp.pi/2,mp.pi,3*mp.pi/2,2*mp.pi])
    seed = mp.hypot(x/sx,z/sz)/mp.sqrt(2)
    lo,hi = seed,seed
    while flux(lo) < 0:
        lo /= 2
    while flux(hi) > 0:
        hi *= 2
    k = mp.findroot(flux,(lo,hi),solver='anderson',verify=False,tol=mp.mpf('1e-28'))
    if sx == sz:
        s = k*sx
        # Radial integral of the Rice density, splitting around the mass.
        f = lambda a: a/s**2*mp.exp(-(a*a+d*d)/(2*s*s))*mp.besseli(0,a*d/s**2)
        p = mp.quad(f,sorted(set([0,max(0,r-12*s),r])))
    else:
        def integrand(t):
            h = r*mp.cos(t)
            gaussian = mp.exp(-((r*mp.sin(t)-x)/(k*sx))**2/2)/(mp.sqrt(2*mp.pi)*k*sx)
            return gaussian*h*(mp.erf((h-z)/(mp.sqrt(2)*k*sz))+mp.erf((h+z)/(mp.sqrt(2)*k*sz)))/2
        p = mp.quad(integrand,[-mp.pi/2,0,mp.pi/2])
    return float(k),float(p)


cases = [(2,0,1,1,.0001),(1.0001,0,1,1,1),(1,0,1,1,1),(.9999,0,1,1,1),
         (0,0,1,1,.1),(1,.6,2,.5,.3),(1,40,10000,1,10),(2,0,1,1,0)]
rows = []
for x,z,sx,sz,r in cases:
    k,p = maximum(*map(mp.mpf,(x,z,sx,sz,r))) if r else (None,0)
    rows.append(dict(miss=[x,z],sigma=[sx,sz],radius=r,scale=k,probability=p))
out = Path(__file__).resolve().parents[1]/'test/fixtures/max_probability.json'
out.write_text(json.dumps(rows,indent=2)+'\n')
