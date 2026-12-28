"""Summarize one isolation run or a series of instrumented full grids."""

import argparse
from collections import defaultdict, namedtuple
from math import sqrt
from pathlib import Path

Row = namedtuple("Row", "arm cell seed wall user system minor major voluntary involuntary calls size")
LIMIT = 5_000_000


def read(path):
    with path.open() as stream:
        for line in stream:
            arm, cell, *numbers = line.split()
            yield Row(arm, cell, *map(int, numbers))


def cpu(row):
    return 1000 * (row.user + row.system)


def rank(values, basis_points=5000):
    return values[(len(values) * basis_points - 1) // 10000]


def distribution(values):
    ordered = sorted(values)
    return " ".join(f"{rank(ordered, q) / 1000:.3f}" for q in (5000, 9000, 9900, 9990, 9999, 10000))


def describe(name, rows):
    n = len(rows)
    misses = sum(r.wall > LIMIT for r in rows)
    z = 1.959964
    center = misses + z * z / 2
    half = z * sqrt(misses * (1 - misses / n) + z * z / 4)
    scale = 100 / (n + z * z)
    print(name, n, "wall_us", distribution(r.wall for r in rows),
          "cpu_us", distribution(map(cpu, rows)), "misses", misses,
          f"95% [{max(0, center - half)*scale:.5f}, {(center + half)*scale:.5f}]%",
          "allocations", sorted({(r.calls, r.size) for r in rows}))
    print("max", *max(rows, key=lambda r: r.wall))


def events(rows):
    cells = defaultdict(list)
    for r in rows:
        cells[r.cell].append(r)
    counts = defaultdict(list)
    for group in cells.values():
        wall = rank(sorted(r.wall for r in group))
        baseline = rank(sorted(map(cpu, group)))
        threshold = rank(sorted(r.minor for r in group), 9990)
        for r in group:
            switch = r.voluntary + r.involuntary > 0
            gap = 5 * (r.wall - cpu(r)) >= 4 * (r.wall - wall)
            fault = r.major > 0 or r.minor > threshold
            flags = (switch, switch and gap and r.wall > wall, r.minor > 0,
                     fault, r.major > 0, switch and fault, cpu(r) > 2 * baseline,
                     cpu(r) > 2 * baseline and not (switch or r.minor or r.major))
            counts["slow" if r.wall > 2 * wall else "normal"].append(flags)
            if r.wall > LIMIT:
                counts["miss"].append(flags)
                print("miss", *r)
    print("group n switch switch+gap minor fault_excess major switch+fault_excess high_cpu high_cpu_alone")
    for label, group in sorted(counts.items()):
        print(label, len(group), *map(sum, zip(*group)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--grid", action="store_true")
    parser.add_argument("files", nargs="+", type=Path)
    args = parser.parse_args()
    groups = defaultdict(list)
    reference = None
    for path in args.files:
        rows = list(read(path))
        if not rows:
            raise ValueError(f"empty file {path}")
        if args.grid:
            cells = {r.cell for r in rows}
            cases = {(r.cell, r.seed) for r in rows}
            if (len({r.arm for r in rows}) != 1 or len(cells) != 114
                    or len(rows) != 7296 or len(cases) != 7296
                    or any(seed not in range(64) for _, seed in cases)
                    or (reference is not None and reference != cases)):
                raise ValueError(f"inconsistent grid in {path}")
            reference = cases
            describe(path.name, rows)
            print("grid p99.9 <= 5 ms", rank(sorted(r.wall for r in rows), 9990) <= LIMIT)
        for r in rows:
            groups[r.arm if args.grid else (r.arm, r.cell, r.seed)].append(r)
    for name, rows in sorted(groups.items()):
        describe(name, rows)
        events(rows)


if __name__ == "__main__":
    main()
