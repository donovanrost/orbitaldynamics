"""Independent normalized-time series, using 96 significant decimal digits."""
from decimal import Decimal as D, getcontext
from pathlib import Path

getcontext().prec = 96
MU, R, J = map(D, ("398600.4418", "6378.1363", "0.00108262668"))
K = MU * R * R * J / 2
arc = [[D(x) for x in line.split(",")[1:]] for line in
       Path("../../packages/orbital_estimation/test/fixtures/full_force_pv.csv").read_text().splitlines()]


def product(a, b, n):
    return sum(x * y for x, y in zip(a, b[n::-1]))


def power(s, out, twice_power, n):
    # s f' = p f s' for f = s^p. The three exponents are negative half integers.
    if not n:
        return 1 / (s[0].sqrt() * s[0] ** ((-twice_power - 1) // 2))
    return sum(((twice_power + 2) * i - 2*n) * s[i] * out[n-i]
               for i in range(1, n+1)) / (2*n*s[0])


def series(state, check=None):
    # t = 60 u. Coefficients of u^n are already scaled to the end of the tick.
    r = [[x, 60*v] for x, v in zip(state[:3], state[3:])]
    s, zz, radial, polar = [], [], [], []
    powers = {p: [] for p in (-3, -5, -7)}
    for n in range(80):
        zz.append(product(r[2], r[2], n))
        s.append(zz[n] + product(r[0], r[0], n) + product(r[1], r[1], n))
        for p, out in powers.items():
            out.append(power(s, out, p, n))
        # Differentiate μ/r + K/r³ − 3K z²/r⁵, collecting the common radial term.
        radial.append(-MU*powers[-3][n] - 3*K*powers[-5][n]
                      + 15*K*product(zz, powers[-7], n))
        polar.append(radial[n] - 6*K*powers[-5][n])
        a = [product(x, f, n) for x, f in zip(r, (radial, radial, polar))]
        if n == 0 and check is not None:
            check(a)
        for x, acc in zip(r, a):
            x.append(3600*acc / ((n+1)*(n+2)))
        yield n, r
    raise ArithmeticError("Taylor tail failed to converge")


def derivatives(state):
    terms = series(state)
    next(terms)
    _, r = next(terms)
    return [2*x[2]/60**2 for x in r] + [6*x[3]/60**3 for x in r]


def advance(state, tol=D("5e-23"), check=None, seconds=60):
    for n, r in series(state, check):
        # Require three successive small coefficients in both state blocks.
        if n >= 6 and all(abs(x[k]) * max(1, D(k)/60) < tol
                          for x in r for k in range(n, n+3)):
            if seconds != 60:
                u = D(seconds)/60
                powers = [D(1)] + [u**k for k in range(1, n+3)]
                return ([sum(a*b for a, b in zip(x, powers)) for x in r] +
                        [sum(k*x[k]*powers[k-1] for k in range(1, n+3))/60 for x in r])
            return [sum(x) for x in r] + [sum(k*v for k, v in enumerate(x))/60 for x in r]
