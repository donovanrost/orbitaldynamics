"""Independent closed-form reference over the exact binary64 fixture inputs."""
import itertools
import sys
from decimal import Decimal as D, localcontext

if not __debug__:
    sys.exit("Assertions must be enabled")

MU = D(398600.4418)
POINTS = [(6000, 3000, 2000), (0.006, 0.003, 0.002)]


def column(position, i, j, step, precision):
    with localcontext() as ctx:
        ctx.prec = precision
        r = [D(x) for x in position]
        radius = sum(x*x for x in r).sqrt()
        u = [x/radius for x in r]
        same = int(i == j)
        force = MU / radius**2
        jac = force / radius * (3*u[i]*u[j] - same)
        second = 3*force / radius**2 * (u[i]*(1-5*u[j]**2) + 2*same*u[j])
        return -force*u[i], jac*step, second*step**2


def verify(lines):
    rows, bounds, battery = {}, [], []
    for line in lines:
        kind, *values = line.split()
        if kind == "partial":
            backend, case, i, j, scale, *out = values
            key = (backend, int(case), int(i), int(j), D(scale))
            assert key not in rows and len(out) == 3
            rows[key] = tuple(D(float(x)) for x in out)
        elif kind == "box":
            bounds.append(tuple(D(float(v)) for v in values))
        elif kind == "battery":
            battery.append(tuple(D(float(v)) for v in values))
        else:
            raise ValueError(kind)

    assert len(rows) == 72 and len(bounds) == 3 and len(battery) == 1
    maxima = {}
    for backend, case, i, j, step in itertools.product(
        ("dual", "jet"), range(2), range(3), range(3), (D(1), D("0.001"))
    ):
        key = backend, case, i, j, step
        got = rows[key]
        ref = column(POINTS[case], i, j, step, 90)
        low = column(POINTS[case], i, j, step, 50)
        # All reference components in these fixtures are nonzero.
        assert all(abs(a-b) < abs(a)*D("1e-46") for a, b in zip(ref, low))
        errors = [abs(a-b) for a, b in zip(got, ref)]
        relative = [e/abs(x) for e, x in zip(errors, ref)]
        if case == 0:
            assert relative[0] <= D("1e-14"), key
            assert errors[1] <= D("1e-19")*step, key
            assert errors[2] <= D("1e-21")*step**2, key
        else:
            assert max(relative) <= D("1e-12"), key
        maxima[backend, case] = max(maxima.get((backend, case), 0), *relative)
    for key, value in sorted(maxima.items()):
        print(key, "max relative error", format(value, ".4E"))

    # Samples regress the implementation. The interval argument is in the study.
    for offset in itertools.product((-1, 0, 1), repeat=3):
        point = tuple(x+y for x, y in zip(POINTS[0], offset))
        for i, (lo, hi) in enumerate(bounds):
            assert lo <= column(point, i, 0, D(1), 90)[0] <= hi
    lo, hi = battery[0]
    assert D("98.9999999999999") <= lo <= 99 and hi == 100
    print("72 derivative rows, 27 positions and the battery enclosure passed")


if __name__ == "__main__":
    with open(sys.argv[1], encoding="ascii") as data:
        verify(data)
