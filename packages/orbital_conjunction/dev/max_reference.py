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
        cuts = [-mp.pi/2,0,mp.pi/2]
        for j in (-24,-12,-6,-2,0,2,6,12,24):
            u = (x+j*k*sx)/r
            if abs(u)<1:
                cuts.append(mp.asin(u))
            v = abs(z+j*k*sz)/r
            if v<1:
                cuts.extend([-mp.acos(v),mp.acos(v)])
        p = mp.quad(integrand,sorted(set(cuts)))
    return float(k),float(p)


cases = [(2,0,1,1,.0001),(1.0001,0,1,1,1),(1,0,1,1,1),(.9999,0,1,1,1),
         (0,0,1,1,.1),(1,.6,2,.5,.3),(1,40,10000,1,10),(2,0,1,1,0)]
# Span four ellipse aspect ratios, radii relative to the minor sigma and
# near-contact, moderate and distant means. Oblique misses rotate the mass
# relative to the covariance axes without changing the hard body.
for ar in (1, 10, 100, 10000):
    for radius, distance in ((.0001,2),(.1,20),(1,2),(10,20)):
        cases.append((.6*ar*distance,.8*distance,ar,1,radius))
    cases.append((ar*2,0,ar,1,.1))
# Strongly curved overlap boundaries at the optimum exercise segmented quadrature.
cases.extend([(1.001,0,10,1,1),(1.0001,0,100,1,1),
              (0,.9999,10,1,1),(0,1,10,1,1),(0,1.001,10,1,1),
              (12,0,10,1,10),(1,0,10000,1,.1)])
rows = []
for x,z,sx,sz,r in cases:
    k,p = maximum(*map(mp.mpf,(x,z,sx,sz,r))) if r else (None,0)
    rows.append(dict(miss=[x,z],sigma=[sx,sz],radius=r,scale=k,probability=p))
out = Path(__file__).resolve().parents[1]/'test/fixtures/max_probability.json'
out.write_text(json.dumps(rows,indent=2)+'\n')
