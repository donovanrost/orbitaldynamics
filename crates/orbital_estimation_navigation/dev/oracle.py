"""Regenerate drift, conditioning and J2 fixtures. See dev/README.md."""
from decimal import Decimal as D
from pathlib import Path
from subprocess import check_output
from time import monotonic
import mpmath as m
from taylor import advance, arc

m.mp.dps = 96
M, eye = m.matrix, m.eye
q = m.mpf("1e-11")
Q = m.diag([q*72000]*3 + [q*60]*3)
F = eye(6)
for i in range(3):
    Q[i, i+3] = Q[i+3, i] = q*1800
    F[i, i+3] = 60


def noise(pos="0.005", vel="0.00005", rho="0"):
    a, b = m.mpf(pos), m.mpf(vel)
    r = m.diag([a*a]*3+[b*b]*3)
    for i in range(3):
        r[i, i+3] = r[i+3, i] = a*b*m.mpf(rho)
    return r


def flat(a):
    return [a[i, j] for i in range(a.rows) for j in range(a.cols)]


def packed(l):
    return [l[i, j] for i in range(6) for j in range(i+1)]


def row(file, *values):
    print(",".join(str(float(x)) for x in values), file=file)


def information(x, p, observations, r):
    # Whiten each independent block before stacking. Keep every epoch,
    # including those with no observation. No normal equations.
    n = 6*(len(observations)+1)
    a = M(n+6*sum(z is not None for z in observations), n)
    b = M(a.rows, 1)
    w = m.cholesky(p)**-1
    a[:6, :6], b[:6, :] = w, w*x
    g, h = m.cholesky(Q)**-1, m.cholesky(r)**-1
    j = n
    for i, z in enumerate(observations, 1):
        k = i*6
        a[k:k+6, k-6:k], a[k:k+6, k:k+6] = -g*F, g
        if z is not None:
            a[j:j+6, k:k+6], b[j:j+6, :] = h, h*z
            j += 6
    orth, upper = m.qr(a)
    inv = (upper[:n, :]**-1)[n-6:, :]
    return inv*orth[:, :n].T*b, inv*inv.T


def drift(file):
    x = M([1, 2, 3, 4, 5, 6])
    for name, p, r, count in [
            ("prefix", noise(), noise(), 4),
            ("gap", noise(), noise(), 5),
            ("precise", noise("10"), noise("0.00001"), 1),
            ("correlated", noise(), noise(rho="0.999999"), 1)]:
        print(name, file=file)
        row(file, *x, *packed(m.cholesky(p)), *flat(r))
        obs = []
        for i in range(1, count+1):
            z = F**i*x + M(["0.001", "-0.002", "0.003", "0.00001", 0, 0])
            obs.append(None if i < count and name == "gap" else z)
            y, cov = information(x, p, obs, r)
            u, values, _ = m.svd(cov)
            row(file, int(obs[-1] is not None), *z, *y, *packed(m.cholesky(cov)),
                *values, *flat(u))
        if name != "prefix":
            yield name, p, r, count, cov


def independent(x, a):
    def potential(*pos):
        d = m.norm(pos)
        return m.mpf("398600.4418")/d*(1-m.mpf("0.00108262668") *
               (m.mpf("6378.1363")/d)**2*(3*(pos[2]/d)**2-1)/2)
    pos = tuple(m.mpf(str(v)) for v in x[:3])
    for i in range(3):
        g = m.diff(potential, pos, tuple(int(i == j) for j in range(3)))
        assert abs(g-m.mpf(str(a[i]))) < m.mpf("1e-90")


def transitions(x, divisor):
    def states(y):
        for i in range(5):
            y = advance(y, D("1e-22")/divisor)
            if i in (0, 4):
                yield M(list(map(str, y)))
    out = [(y, M(6)) for y in states(x)]
    for j in range(6):
        h = (D("0.001") if j < 3 else D("1e-6"))/divisor
        delta = [h*int(i == j) for i in range(6)]
        plus, minus = [states([v+sign*d for v, d in zip(x, delta)]) for sign in (1, -1)]
        for (_, phi), hi, lo in zip(out, plus, minus):
            phi[:, j] = (hi-lo)/(2*m.mpf(str(h)))
    return out


def gravity(file):
    worst = [0]*3
    for x in arc[10:51:10]:
        advance(x, check=lambda a: independent(x, a))
        coarse, fine = transitions(x, 1), transitions(x, 2)
        for (a, f), (b, g) in zip(coarse, fine):
            err = [m.norm((a-b)[:3]), m.norm((a-b)[3:]), max(map(abs, flat(f-g)))]
            worst = list(map(max, worst, err))
        (y, phi), (end, stm) = fine
        r = noise()
        p = phi*r*phi.T+Q
        z = y+M(["0.002", "0.001", "-0.004", "0.00001", "-0.00002", 0])
        k = p*(p+r)**-1
        posterior = (eye(6)-k)*p*(eye(6)-k).T+k*r*k.T
        row(file, *x, *end, *flat(stm), *z, *(y+k*(z-y)), *packed(m.cholesky(posterior)))
    print("Taylor refinement km, km/s, STM", list(map(float, worst)))
    assert all(x < y for x, y in zip(worst, (5e-7, 5e-9, 2e-7)))


def score(name, method, p, ref):
    u, values, _ = m.svd(ref)
    err = max(abs((u[:, i].T*p*u[:, i])[0]/values[i]-1) for i in range(6))
    norm = m.svd(p, compute_uv=False)[0]
    asym = m.svd(p-p.T, compute_uv=False)[0]/norm
    neg = max(0, -m.eigsy((p+p.T)/2, eigvals_only=True)[0])/norm
    print(name, method, "directional, asymmetry, negative", *map(float, (err, asym, neg)))
    if method == "orthogonal":
        assert err <= 1e-5 and max(asym, neg) <= 1e-12


def conditioning(cases):
    out = check_output(["cargo", "test", "--locked", "--offline", "--release", "--lib",
                        "drift_reference", "--", "--nocapture"], text=True)
    for name, prior, r, count, ref in cases:
        line, = [s for s in out.splitlines() if s.startswith("dense "+name+" ")]
        data = list(map(float, line.split()[2:]))
        score(name, "orthogonal", M([data[i:i+6] for i in range(0, 36, 6)]), ref)
        # Round each matrix operation to 53 bits, including the common gain.
        with m.workprec(53):
            p = prior
            for _ in range(count):
                p = F*p*F.T+Q
            k = p*(p+r)**-1
            sub = p-k*p
            joseph = (eye(6)-k)*p*(eye(6)-k).T+k*r*k.T
        score(name, "subtractive", sub, ref)
        score(name, "Joseph", joseph, ref)


start = monotonic()
with Path("dev/j2.csv").open("w") as f:
    gravity(f)
with Path("dev/drift.csv").open("w") as f:
    cases = list(drift(f))
conditioning(cases)
print("seconds", monotonic()-start)
