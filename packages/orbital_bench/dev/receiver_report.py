"""Decode the receiver scorer, require complete grids and tabulate screen crossings."""
import csv
from itertools import product
from math import isfinite
from pathlib import Path
from sys import argv

from receiver_grid import cells, mandatory, positions, profiles, velocities

KEY = "model arc metres cm_s tenths tau drop_pct"
CHECK = "nees nis mse_x mse_y mse_z mse_vx mse_vy mse_vz"
SCREEN = "available failed frame rate accel max_frame max_rate max_accel seed_frame seed_rate seed_accel lower upper"
MATCH = "matched " + " ".join(f"matched_{arm}_{item}" for arm in "ELD" for item in "failed frame rate accel".split())
PAIR = " ".join(f"{pair}_{item}" for pair in ("LD", "LE", "ED") for item in ("left", "right", "p"))
TAIL = "coasted expired edits m_rms m_s_rms N_first N_age O_first O_age"
CAL = "bin n frame_ratio rate_ratio " + " ".join(
    f"within_{s}_{name}" for s in (1, 3) for name in ("rx", "ry", "rz", "wx", "wy", "wz"))


def screen(name):
    return " ".join(f"{name}_{item}" for item in SCREEN.split())


def read(path):
    result = {}
    for line in Path(path).read_text().splitlines():
        kind, model, *data = line.split()
        length = {"control": 1, "cell": 6, "cal": 7}[kind]
        key = (kind, model, *map(int, data[:length]))
        row = list(map(float, data[length:]))
        if key in result:
            assert kind == "control" and result[key] == row
        result[key] = row
    return result


def export(data, out):
    columns = {"control": f"model tau {CHECK}", "cal": f"{KEY} {CAL}",
               "cell": " ".join([KEY, CHECK, screen("L"), MATCH, PAIR,
                                 screen("N"), screen("O"), TAIL])}
    for kind, names in columns.items():
        with (out / (kind + ".csv")).open("w", newline="") as stream:
            writer = csv.writer(stream)
            assert len(set(names.split())) == len(names.split())
            writer.writerow(names.split())
            for (tag, *key), row in sorted(data.items()):
                if tag == kind:
                    assert len(key)+len(row) == len(names.split())
                    writer.writerow([*key, *row])


def check(data, other):
    assert data.keys() == other.keys()
    differences = 0
    for key, row in data.items():
        if key[0] == "cal":
            indices = [0, *range(3, 15)]
        elif key[0] == "cell":
            indices = [21, 22, 26, 30, 34, 35, 37, 38, 40, 41, 69, 70, 71]
            for start in (8, 43, 56):
                indices.extend(range(start, start+5))
                indices.extend(range(start+8, start+11))
            indices.extend(range(74, min(len(row), len(other[key]))))
            for r in (row, other[key]):
                for metric, limit in zip(r[:1]+r[2:8], [6.216592]+[1.09]*6):
                    if abs(metric/limit-1) < 1e-8:
                        print("near consistency limit", key, metric)
            if passed(row) != passed(other[key]):
                differences += 1
                print("pass changed", key)
        else:
            continue
        for i in indices:
            if row[i] != other[key][i]:
                differences += 1
                print("difference", key, i, row[i], other[key][i])
    print("discrete differences", differences)
    assert not differences


def passed(r):
    return (r[0] <= 6.216592 and max(r[2:8]) <= 1.09 and r[9]*500 <= r[8]
            and r[44] <= 2 and r[57] <= 2 and min(r[i] for i in (19, 54, 67)) >= .95
            and r[72] <= 50 and r[73] <= .3)


def brackets(rows, out):
    with (out / "brackets.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow("model arc sweep window component start transitions".split())
        for name, arc, (window, offset), (j, component) in product(
                "WOGM", [0, 1, 2, 3, "all"], zip("LNO", (8, 43, 56)),
                enumerate(("frame", "rate", "accel"))):
            def ok(cell):
                for i in range(4) if arc == "all" else [arc]:
                    r = rows[name, i, *cell]
                    denominator = r[8] if window == "L" else 1000
                    if not denominator or r[offset+2+j]*500 > denominator:
                        return False
                return True

            def sweep(label, points):
                flags = [(x, ok(cell)) for x, cell in points]
                changes = [f"{x}/{y}" for (x, a), (y, b) in zip(flags, flags[1:]) if a != b]
                writer.writerow([name, arc, label, window, component, "pass" if flags[0][1] else "fail",
                                 " ".join(changes) or "none"])

            for f, t in profiles:
                sweep(f"v{f}", [(v, (5, v, f, t, 0)) for v in (*velocities, 80, 100)])
                sweep(f"p{f}", [(p, (p, 5, f, t, 0)) for p in positions])
            sweep("tau", [(t, (5, 5, 9, t, 0)) for t in (60, 300, 900, 3600)])
            sweep("fraction", [(f, (5, 5, f, 900 if f else 0, 0)) for f in (0, 5, 9)])


def main():
    data = read(argv[1])
    if len(argv) == 4:
        check(data, read(argv[3]))
    out = Path(argv[2])
    out.mkdir(exist_ok=True)
    grid = set(cells) | {(5, v, f, t, 0) for v in (80, 100) for f, t in profiles}
    rows = {}
    for name, i, cell in product("WOGM", range(4), sorted(grid)):
        source = "W" if name == "M" and cell[2] == 0 else name
        key = (source, i, *cell)
        r = data["cell", *key]
        assert all(map(isfinite, r[8:] if cell[4] else r))
        rows[name, i, *cell] = r
        for age in range(7):
            assert all(map(isfinite, data["cal", *key, age]))
    for name, t in product("WOGM", (0, 60, 300, 900)):
        means = data["control", name, t][:2]
        if name == "M" or (name == "W" and not t):
            assert min(means) >= 5.787197
        if name != "W" or not t:
            assert max(means) <= 6.216592
    export(data, out)
    brackets(rows, out)
    for name in "WOGM":
        accepted = [c for c in mandatory if all(passed(rows[name, i, *c]) for i in range(4))]
        print(name, "all-arc mandatory passes", accepted)


if __name__ == "__main__":
    main()
