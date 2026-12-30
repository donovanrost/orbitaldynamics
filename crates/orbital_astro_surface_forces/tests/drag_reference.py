"""Regenerate drag.csv with Python 3. SI force law differentiated in Decimal."""
from decimal import Decimal as D, getcontext
from pathlib import Path

getcontext().prec = 60
omega = D("0.00007292115")
cd = D("2.2")
height = D(60000)
radius = D("6378136.3")
rotation = [[0, -omega, 0], [omega, 0, 0], [0, 0, 0]]


def norm(v):
    return sum(x*x for x in v).sqrt()


def reference(state):
    r, v = [[D(x)*1000 for x in part] for part in (state[:3], state[3:])]
    length = norm(r)
    rho = D("3.89e-12")*((radius + 400000 - length)/height).exp()
    u = [v[i] - sum(a*b for a, b in zip(row, r)) for i, row in enumerate(rotation)]
    speed = norm(u)
    k = -cd*D(2)/(2*250)
    acceleration = [k*rho*speed*x for x in u]
    # Directional product rule, perturbing one SI coordinate at a time.
    columns = []
    for j in range(6):
        du = [-row[j] if j < 3 else int(i == j-3) for i, row in enumerate(rotation)]
        ds = sum(x*y for x, y in zip(u, du))/speed
        drho = -rho*r[j]/(length*height) if j < 3 else 0
        columns.extend(k*((drho*speed + rho*ds)*x + rho*speed*y) for x, y in zip(u, du))
    return [*state, rho, -1000*rho/height, *(x/1000 for x in acceleration),
            *columns, *(x/(1000*cd) for x in acceleration)]


with Path(__file__).with_name("drag.csv").open("w") as out:
    for case in ("7000 0 0 0 7.55 0", "5000 -4000 2300 3.75 6.25 -2", "-500 6300 -3200 -6 -2 3"):
        print(*reference(case.split()), sep=",", file=out)
