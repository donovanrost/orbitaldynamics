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


FIELDS = {
    "control": CHECK.split(),
    "cal": CAL.split()[1:],
    "cell": " ".join([CHECK, screen("L"), MATCH, PAIR, screen("N"), screen("O"), TAIL]).split(),
}
KEYS = {"control": "model tau", "cell": KEY, "cal": KEY + " bin"}


def read(path):
    result = {}
    for line in Path(path).read_text().splitlines():
        kind, model, *data = line.split()
        length = len(KEYS[kind].split()) - 1
        key = (kind, model, *map(int, data[:length]))
        row = dict(zip(FIELDS[kind], map(float, data[length:]), strict=True))
        if key in result:
            assert kind == "control" and result[key] == row
        result[key] = row
    return result


def export(data, out):
    for kind, fields in FIELDS.items():
        names = KEYS[kind] + " " + " ".join(fields)
        with (out / (kind + ".csv")).open("w", newline="") as stream:
            writer = csv.writer(stream)
            assert len(set(names.split())) == len(names.split())
            writer.writerow(names.split())
            for (tag, *key), row in sorted(data.items()):
                if tag == kind:
                    assert len(key)+len(row) == len(names.split())
                    writer.writerow([*key, *row.values()])


def check(data, other, continuous=False):
    assert data.keys() == other.keys()
    differences = 0
    for key, row in data.items():
        if continuous:
            for field, v in row.items():
                w = other[key][field]
                assert abs(v-w) <= 1e-9 + 1e-10*abs(v), (key, field, v, w)
        if key[0] == "cal":
            counts = [k for k in row if k == "n" or k.startswith("within_")]
        elif key[0] == "cell":
            counts = ["matched", "coasted", "expired", "edits"]
            counts.extend(k for k in row if k.endswith(("_failed", "_left", "_right", "_first", "_age")))
            for window in "LNO":
                counts.extend(f"{window}_{k}" for k in SCREEN.split()
                              if k in ("available", "frame", "rate", "accel") or k.startswith("seed_"))
            for r in (row, other[key]):
                for field in ["nees", *CHECK.split()[2:]]:
                    limit = 6.216592 if field == "nees" else 1.09
                    if abs(r[field]/limit-1) < 1e-8:
                        print("near consistency limit", key, field, r[field])
            if passed(row) != passed(other[key]):
                differences += 1
                print("pass changed", key)
        else:
            continue
        for field in counts:
            if row[field] != other[key][field]:
                differences += 1
                print("difference", key, field, row[field], other[key][field])
    print("discrete differences", differences)
    assert not differences


def passed(r):
    return (r["nees"] <= 6.216592 and max(r[k] for k in CHECK.split()[2:]) <= 1.09
            and r["L_failed"]*500 <= r["L_available"]
            and r["N_failed"] <= 2 and r["O_failed"] <= 2
            and min(r[f"{w}_lower"] for w in "LNO") >= .95
            and r["m_rms"] <= 50 and r["m_s_rms"] <= .3)


def brackets(rows, out):
    with (out / "brackets.csv").open("w", newline="") as stream:
        writer = csv.writer(stream)
        writer.writerow("model arc sweep window component start transitions".split())
        for name, arc, window, component in product(
                "WOGM", [0, 1, 2, 3, "all"], "LNO", ("frame", "rate", "accel")):
            def ok(cell):
                for i in range(4) if arc == "all" else [arc]:
                    r = rows[name, i, *cell]
                    denominator = r["L_available"] if window == "L" else 1000
                    if not denominator or r[f"{window}_{component}"]*500 > denominator:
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
    reduced = "--mandatory" in argv
    comparison = [arg for arg in argv[3:] if arg != "--mandatory"]
    if comparison:
        [path] = comparison
        check(data, read(path), continuous=reduced)
    out = Path(argv[2])
    out.mkdir(exist_ok=True)
    grid = set(cells) | {(5, v, f, t, 0) for v in (80, 100) for f, t in profiles}
    if reduced:
        grid = set(mandatory)
    rows = {}
    for name, i, cell in product("WOGM", range(4), sorted(grid)):
        source = "W" if name == "M" and cell[2] == 0 else name
        key = (source, i, *cell)
        r = data["cell", *key]
        assert all(isfinite(v) for k, v in r.items() if not cell[4] or k not in CHECK.split())
        rows[name, i, *cell] = r
        for age in range(7):
            assert all(map(isfinite, data["cal", *key, age].values()))
    for name, t in product("WOGM", (0, 60, 300, 900)):
        means = [data["control", name, t][k] for k in ("nees", "nis")]
        if name == "M" or (name == "W" and not t):
            assert min(means) >= 5.787197
        if name != "W" or not t:
            assert max(means) <= 6.216592
    export(data, out)
    if reduced:
        with (out / "decisions.csv").open("w", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow([*KEY.split(), "passed"])
            for (name, i, *cell), r in sorted(rows.items()):
                writer.writerow([name, i, *cell, passed(r)])
    else:
        brackets(rows, out)
    for name in "WOGM":
        accepted = [c for c in mandatory if all(passed(rows[name, i, *c]) for i in range(4))]
        print(name, "all-arc mandatory passes", accepted)


if __name__ == "__main__":
    main()
