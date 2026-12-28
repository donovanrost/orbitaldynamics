"""Check dense ground arcs and generate independent positive controls in scratch."""
from decimal import Decimal as D
from math import dist
from pathlib import Path
from random import Random
from struct import iter_unpack, pack
from sys import argv
from taylor import advance, arc, derivatives


def read(path):
    rows = list(iter_unpack("<6d", path.read_bytes()))
    assert len(rows) == 1809
    return rows


def compare(a, b):
    errors = [max(dist(x[j:j+3], y[j:j+3]) for x, y in zip(a, b, strict=True))
              for j in (0, 3)]
    print("PV km km/s", *errors)
    assert errors[0] <= 1e-6 and errors[1] <= 1e-9


def controls(path):
    q = D("1e-11")
    a = (q*60**3/3).sqrt()
    b = q*1800/a
    c = (q*60-b*b).sqrt()
    with path.open("wb") as out:
        for seed in range(6000000, 6001000):
            rng = Random(seed)
            state = arc[0]
            out.write(pack("<6d", *state))
            for _ in range(10):
                z = [D(rng.gauss(0, 1)) for _ in range(6)]
                dv = [b*x+c*y for x, y in zip(z[:3], z[3:])]
                state = [x+y for x, y in zip(advance(state), [a*x for x in z[:3]] + dv)]
                out.write(pack("<6d", *state))


root = Path(argv[1])
for i in range(4):
    full = read(root / f"full{i}")
    compare(full, read(root / f"half{i}"))
    if len(argv) > 2:
        compare(full, read(Path(argv[2]) / f"full{i}"))
    zonal = read(root / f"zonal{i}")
    initial = list(map(D, zonal[0]))
    for t in (4, 30, 60):
        row = advance(initial, seconds=t)
        actual = list(zonal[t])
        for weights in ((1, -8, 0, 8, -1), (-1, 16, -30, 16, -1)):
            actual.extend(sum(w*(zonal[t+j-2][k]-zonal[t][k])
                              for j, w in enumerate(weights))/12 for k in range(3, 6))
        expected = list(map(float, row + derivatives(row)))
        for j, limit in enumerate((1e-5, 1e-8, 1e-10, 1e-12)):
            block = slice(3*j, 3*j+3)
            error = dist(actual[block], expected[block])
            assert error <= limit, (i, t, j, error)
    print("60 s model offset", dist(full[60][:3], zonal[60][:3]), dist(full[60][3:], zonal[60][3:]))
if len(argv) == 2:
    controls(root / "control")
