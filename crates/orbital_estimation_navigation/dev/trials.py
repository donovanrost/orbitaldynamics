"""Paired Monte Carlo. Run from the crate directory with Python 3.12."""
import os
from pathlib import Path
from decimal import Decimal as D
from struct import pack, iter_unpack
from subprocess import check_output, run
from statistics import mean
from time import monotonic
from taylor import arc, advance

start = monotonic()
run(["cargo", "build", "--release", "--locked", "--offline"], check=True)
stream = check_output(["elixir", "-e", """
:io.setopts(:standard_io, encoding: :latin1)
for i <- 1..1000 do
  :rand.seed(:exsss, {617, 719, i})
  IO.binwrite(for _ <- 1..126, into: <<>>, do: <<:rand.normal()::float-little>>)
end
"""])
draws = iter_unpack("<6d", stream)
sig = [D("0.005")]*3 + [D("0.00005")]*3
lower = [s if i == j else 0 for i, s in enumerate(sig) for j in range(i+1)]
cov = [s*s if i == j else 0 for i, s in enumerate(sig) for j in range(6)]
q = D("1e-11")
a = (q*60**3/3).sqrt()
b = q*1800/a
c = (q*60-b*b).sqrt()
profiles = ["unedited", "white", "60", "300"]
rho = [D(0), D(0), D(-1).exp(), D("-0.2").exp()]
gain = [(1-r*r).sqrt() for r in rho]
batch = bytearray()
terminals = []


def noise():
    return [s*D(x) for s, x in zip(sig, next(draws))]


def add(x, y):
    return [a+b for a, b in zip(x, y)]


for trial in range(1000):
    truth = arc[0]
    initial = noise()
    errors = [initial]*4
    arcs = [bytearray(pack("<IBqq27d", 10, int(i == 0), 0, 0,
                           *add(truth, initial), *lower)) for i in range(4)]
    for k in range(1, 11):
        z = list(map(D, next(draws)))
        increment = [a*x for x in z[:3]] + [b*x+c*y for x, y in zip(z[:3], z[3:])]
        truth = add(advance(truth), increment)
        white = noise()
        for i, tape in enumerate(arcs):
            errors[i] = [rho[i]*e+gain[i]*w for e, w in zip(errors[i], white)]
            t = k*60_000_000_000
            tape.extend(pack("<qBq42d", t, 1, t, *add(truth, errors[i]), *cov))
    terminals.append(list(map(float, truth)))
    batch.extend(b"".join(arcs))

assert next(draws, None) is None
target = Path(os.environ.get("CARGO_TARGET_DIR", "../../target"))
output = check_output([target / "release/orbital_estimation_navigation"], input=batch)
rows = iter_unpack("<BdBqqIII27d", output)
stats = [([], [], 0, 0) for _ in profiles]
for truth in terminals:
    for i, (nees, nis, edited, expired) in enumerate(stats):
        for k in range(1, 11):
            status, score, valid, tag, last, accepted, rejected, missing, *data = next(rows)
            assert status in (2, 9, 11, 12)
            edited += status == 9
            expired += status == 11
            if k == 5 and valid:
                nis.append(score)
        if valid:
            w = []
            for j, x in enumerate(truth):
                p = 6+j*(j+1)//2
                w.append((data[j]-x-sum(v*data[p+h] for h, v in enumerate(w)))/data[p+j])
            nees.append(sum(v*v for v in w))
        stats[i] = nees, nis, edited, expired
assert next(rows, None) is None
for name, (nees, nis, edited, expired) in zip(profiles, stats):
    print(name, len(nees), mean(nees), len(nis), mean(nis), edited, expired)
print("seconds", monotonic()-start)
for values in stats[0][:2]:
    assert len(values) == 1000 and 5.787197 <= mean(values) <= 6.216592
