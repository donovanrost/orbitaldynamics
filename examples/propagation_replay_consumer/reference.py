import numpy as np
import erfa
from math import atan2, degrees, hypot
from pathlib import Path

assert erfa.__version__ == "2.0.1.5" and np.__version__ == "2.4.6"

DAY = 86400
BIAS = erfa.pmat06(2451545., 0.).T


class Earth:
    """Relative seconds keep the UT1 fraction separate from the integral day."""
    def __init__(self, line):
        inputs = np.fromstring(line, sep=" ")
        self.origin = int(inputs[0])
        self.jd = 2451545 + self.origin // DAY
        days = inputs[-65:-30].reshape(5, 7)
        self.tai = days[:, 0] - self.origin + days[:, 1]
        self.data = days[:, 2:]

    def delta(self, t):
        return erfa.dtdb(self.jd, (self.origin % DAY + t) / DAY, 0., 0., 0., 0.)

    def rotation(self, tt, project=False):
        tai = tt - 32.184
        i = np.searchsorted(self.tai, tai) - 2
        x = self.tai[i:i+4]
        weights = [np.prod((tai - np.delete(x, j)) / (a - np.delete(x, j)))
                   for j, a in enumerate(x)]
        dut, xp, yp, dx, dy = weights @ self.data[i:i+4]
        f = (self.origin % DAY + tt) / DAY
        ut1 = (self.origin % DAY + tai + dut) / DAY
        if project:
            # The ground ERA input is UT1 projected to a single binary64.
            ut1 = (self.origin % DAY + ((self.origin + (tai+dut)) - self.origin)) / DAY
        x, y, s = erfa.xys06a(self.jd, f)
        q = erfa.c2ixys(x + dx * erfa.DMAS2R, y + dy * erfa.DMAS2R, s)
        w = erfa.pom00(xp * erfa.DAS2R, yp * erfa.DAS2R, erfa.sp00(self.jd, f))
        return erfa.c2tcio(q, erfa.era00(self.jd, ut1), w) @ BIAS

    def state(self, tt, r, v, project=False):
        m = self.rotation(tt, project)
        def diff(h):
            return (self.rotation(tt+h) - self.rotation(tt-h)) / (2*h)
        rate = (4*diff(12.) - diff(24.)) / 3
        return np.r_[m @ r, m @ v + rate @ r]


def elevation(r):
    # WGS84 equator, Greenwich meridian. Up = +X, east = +Y, north = +Z.
    return degrees(atan2(r[0] - 6378.137, hypot(r[1], r[2])))


def root(fn, lo, hi):
    sign = fn(lo) > 0
    assert sign != (fn(hi) > 0)
    for _ in range(42):
        mid = (lo + hi) / 2
        if (fn(mid) > 0) == sign:
            lo = mid
        else:
            hi = mid
    return (lo + hi) / 2


def disk(r, sun):
    ray = sun - r
    ray /= np.linalg.norm(ray)
    a = np.arcsin(695700 / np.linalg.norm(sun - r))
    b = np.arcsin(6378.1363 / np.linalg.norm(r))
    c = np.arctan2(np.linalg.norm(np.cross(ray, -r)), ray @ -r)
    if c >= a + b:
        light = 1.
    elif c <= b - a:
        light = 0.
    else:
        # Two circular segments. Use atan2 to avoid acos near tangency.
        x = (c*c + a*a - b*b) / (2*c)
        h = np.sqrt(a*a - x*x)
        dark = a*a*atan2(h, x) + b*b*atan2(h, c-x) - c*h
        light = 1 - dark/(np.pi*a*a)
    return c-a-b, c+a-b, light, -ray[1]


def generate(earth, folder):
    start = earth.origin
    read = lambda name: np.loadtxt(folder / f"{name}.{start}", delimiter=",")
    seconds = read("seconds")
    frames = read("frames")
    power = read("power")

    def sample(t):
        # Four-point Lagrange interpolation on 1 s scalar samples around a root.
        i = int(t) - 1
        x = np.arange(i, i+4)
        return sum(np.prod((t-np.delete(x,j))/(a-np.delete(x,j))) * seconds[a]
                   for j,a in enumerate(x))

    def angle(t, full):
        _, tt, *state = sample(t)
        return elevation(earth.rotation(t-earth.delta(t) if full else tt) @ state[:3])

    full = np.array([earth.state(t-earth.delta(t), row[2:5], row[5:8])
                     for t, row in zip(range(0,6001,60), seconds[::60])])
    matched = np.array([earth.state(row[1], row[2:5], row[5:8])
                        for row in seconds[::60]])
    residual = np.max(abs(matched-frames), axis=0)
    print(start, "ERFA at common TT", residual)
    projected = np.array([earth.state(row[1], row[2:5], row[5:8], project=True)
                          for row in seconds[::60]])
    common = np.max(abs(projected-frames), axis=0)
    print(start, "ERFA at common TT and projected UT1", common)
    assert max(common[:3]) < 2e-8 and max(common[3:]) < 2e-11
    error = np.max(abs(full-frames), axis=0)
    delta = max(abs(t-tt-earth.delta(t)) for t,tt in seconds[:,:2])
    print(start, "ERFA max", error, "clock", delta)
    assert max(error[:3]) <= 3e-6 and max(error[3:]) <= 3e-9 and delta <= 5e-6
    angles = np.array([elevation(row) for row in full])
    first, *_, last = np.flatnonzero(angles >= 0)
    assert np.all(angles[first:last+1] >= 0)
    windows = [first, last]
    for i in [first-1, last]:
        windows.append(60*(i - angles[i]/(angles[i+1]-angles[i])))
    for use_full in (False, True):
        for i in [first-1, last]:
            windows.append(root(lambda t: angle(t, use_full), 60*i, 60*(i+1)))
    for j,lo,hi in [(0,600,613),(1,613,625),(1,2650,2664),(0,2664,2680)]:
        def margin(t):
            row = sample(t)
            return disk(row[2:5],row[8:])[j]
        windows.append(root(margin,lo,hi))
    print("windows and contacts", windows)
    energy, stored = 50., 8.
    rows = []
    issue = None
    for i, row in enumerate(power):
        left, right = row[:2]
        dt = right-left
        _,_,light,cosine = disk(row[2:5],row[8:])
        assert (0 < light < 1) == (i in (61,266))
        watts = 1000 * 0.3 * 0.25 * 0.8 * max(0,cosine) * light
        rate = (watts-50) * (0.9 if watts>=50 else 1/0.8) / 3600
        before = energy
        energy += dt*rate
        assert 0 < energy < 100
        if issue is None and energy < 20:
            issue = [i,left+(20-before)/rate,energy-20]
        service = first <= i//6 <= last
        stored += dt*(3-2*service)
        rows.append([right, light, watts, energy, stored])
    print("first reserve",issue)
    assert issue
    np.savetxt(folder/f"events.{start}",[windows+issue],fmt="%.17g")
    np.savetxt(folder/f"resources.{start}",rows,fmt="%.17g")


if __name__ == "__main__":
    import sys
    grid = Path(__file__).parent.parent / "earth_frame_consumer/src/grid.txt"
    for line in grid.read_text().splitlines():
        generate(Earth(line), Path(sys.argv[1]))
