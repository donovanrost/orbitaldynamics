"""Generate independent third-body accelerations using 80-digit decimal arithmetic."""
from decimal import Decimal as D, getcontext
import csv
from pathlib import Path

getcontext().prec = 80
sun = (143000000, 39000000, -14800000)
moon = (310000, -207000, 86000)
jupiter = (-720000000, 251000000, 98000000)
with Path(__file__).with_name("acceleration.csv").open("w", newline="") as out:
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow("case gm sx sy sz rx ry rz ax ay az".split())
    for body, gm, source in [
        ("sun", "132712440041.27942", sun),
        ("moon", "4902.80011845755", moon),
        ("jupiter_barycenter", "126712764.1", jupiter),
    ]:
        for label, r in [
            ("leo", (6600, 1300, -1700)), ("geo", (-18500, 37000, 8000)),
            ("heo", (37000, -5200, 11500)), ("cislunar", (146000, 126000, 53000)),
            ("origin", (0, 0, 0)), ("near", tuple(a+b for a,b in zip(source, (4,-3,2)))),
        ]:
            s = list(map(D, source))
            d = [x-y for x,y in zip(s,r)]
            def cube(v):
                squared = sum(x*x for x in v)
                return squared * squared.sqrt()
            a = [D(gm)*(x/cube(d)-y/cube(s)) for x,y in zip(d,s)]
            writer.writerow([body+"_"+label, gm, *source, *r, *a])
