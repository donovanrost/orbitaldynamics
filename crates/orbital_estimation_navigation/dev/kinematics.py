"""Independent query references. Run from the navigation crate."""
from decimal import Decimal as D
from pathlib import Path
import mpmath as m
from taylor import MU, arc, advance, derivatives

m.mp.dps = 96
mu = m.mpf(str(MU))
times = (0, 1, 10**9, 15*10**9, 295*10**8, 30*10**9, 4525*10**7, 59*10**9, 60*10**9)


def inclined():
    a, e, i, node, w, mean = map(m.mpf, ("7200", ".03", ".7", ".4", ".3", ".8"))
    E = m.findroot(lambda x: x-e*m.sin(x)-mean, mean)
    p = m.matrix([m.cos(node), m.sin(node), 0])
    q = m.matrix([-m.sin(node)*m.cos(i), m.cos(node)*m.cos(i), m.sin(i)])
    x = m.cos(w)*p + m.sin(w)*q
    y = m.sqrt(1-e*e)*(m.cos(w)*q - m.sin(w)*p)
    r = a*((m.cos(E)-e)*x + m.sin(E)*y)
    v = m.sqrt(mu/a)/(1-e*m.cos(E))*(-m.sin(E)*x + m.cos(E)*y)
    return list(r) + list(v)


def kepler(state, t):
    # Lagrange f and g in terms of the eccentric anomaly increment.
    r, v = m.matrix(state[:3]), m.matrix(state[3:])
    d = m.norm(r)
    a = 1/(2/d-m.fdot(v, v)/mu)
    n = m.sqrt(mu/a**3)
    sigma = m.fdot(r, v)/m.sqrt(mu*a)
    E = m.findroot(lambda x: x-(1-d/a)*m.sin(x)+sigma*(1-m.cos(x))-n*t, n*t)
    x = (1-a/d*(1-m.cos(E)))*r + (t+(m.sin(E)-E)/n)*v
    h = m.norm(x)
    y = -n*a*a*m.sin(E)/(d*h)*r + (1-a/h*(1-m.cos(E)))*v
    return [*x, *y, *(-mu/h**3*x), *(-mu/h**3*(y-3*m.fdot(x, y)/h**2*x))]


def write(file, model, ns, row):
    print(model, ns, *(float(x) for x in row), sep=",", file=file)


with Path("dev/kinematics.csv").open("w") as file:
    for start in arc[10:51:10]:
        for ns in times:
            state = advance(start, seconds=D(ns)/10**9)
            write(file, "j2", ns, state + derivatives(state))
    for start in [inclined(), list(map(lambda x: m.mpf(str(x)), arc[0]))]:
        for ns in times:
            write(file, "kepler", ns, kepler(start, m.mpf(ns)/10**9))
