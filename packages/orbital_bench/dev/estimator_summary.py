"""Summarize the recorder's whitespace table. No external packages."""
import csv
import math
import sys
from collections import defaultdict
from statistics import median


def wilson(hits, count):
    if not count:
        return (0, 1)
    z = 1.959963984540054
    p = hits / count
    center = hits + z*z/2
    radius = z*math.sqrt(count*p*(1-p) + z*z/4)
    return tuple((center + sign*radius)/(count + z*z) for sign in (-1, 1))


def summarize(name, rows):
    assert sorted(r["seed"] for r in rows) == list(range(256))

    def total(key):
        return sum(r[key] for r in rows)

    def p95(key):
        return sorted(r[key] for r in rows)[243]

    def interval(key, size=256):
        hits = total(key)
        lo, hi = wilson(hits, size)
        print(f" {key}={hits}/{size} [{lo:.4f},{hi:.4f}]", end="")
        return lo >= .95

    print(name, end="")
    gates = {key: interval(key) for key in
             ("covered360", "knowledge360", "tracking360", "ape")}
    gates["availability"] = interval("execute", total("eligible"))
    if not total("execute"):
        print(" no permissive opportunity", end="")
    print()
    for epoch in ("300", "360"):
        valid = [r for r in rows if r["covered"+epoch]]
        for limit in ("k", "grant"):
            misses = sum(r["ake"+epoch] > (r["k"+epoch] if limit == "k" else 15000)
                         for r in valid)
            lo, hi = wilson(misses, len(valid))
            print(f" {epoch} {limit} misses={misses}/{len(valid)} [{lo:.4f},{hi:.4f}]")
    for key, count in (("miss", "valid"), ("over", "valid"), ("angle", "checks"),
                       ("speed", "checks"), ("drift_miss", "drift_checks")):
        n, d = total(key), total(count)
        rate = n/d if d else math.nan
        label = f"{rate:.4%}" if d else "unavailable"
        print(f" {key}={n}/{d} ({label})", end="")
        gates[key] = None if not d else rate <= (.003 if count == "valid" else 0)
    print()
    print(" sums", {k: total(k) for k in (
        "alarms", "exposure", "suppressed", "basis", "coincident_k",
        "coincident_d", "coincident_c", "unresolved", "ambiguous")})
    print(" outcomes", {epoch: [sum(r["decision"+epoch] == i for r in rows)
                               for i in range(3)] for epoch in ("300", "360")})
    print(" first AKE miss", min(((r["seed"], r["first"]) for r in rows
                                  if r["first"] != 999), default=None))
    print(" detected", sum(r["delay"] != 999 for r in rows),
          "twelve", sum(r["exposure"] == 12 for r in rows),
          "p95", {k: p95(k) for k in ("delay", "recovered", "active", "peak")})
    valid = [r for r in rows if r["covered360"]]
    if valid:
        keys = ["x", "wt", "growth"] + [f"d{i}" for i in range(11)]
        print(" median terms and drift", [median(r[k] for r in valid) for k in keys])
    return gates


def main():
    cells = defaultdict(list)
    for row in csv.DictReader(sys.stdin, delimiter=" "):
        cell = row.pop("cell")
        cells[row.pop("paired"), cell].append({k: int(v) for k, v in row.items()})
    for arm in ("0", "1"):
        print("Paired", arm)
        results = {c: summarize(c, rows) for (a, c), rows in cells.items() if a == arm}
        for key in results["nominal"]:
            changes = []
            for low in [c for c in results if c.endswith("-")] + ["period"]:
                levels = (["nominal", "period2", "period4"] if low == "period"
                          else [low, "nominal", low[:-1]+"+"])
                for a, b in zip(levels, levels[1:]):
                    x, y = results[a][key], results[b][key]
                    if x != y:
                        changes.append((a, b, x, y))
            print("brackets", key, changes or "no crossing within range")


if __name__ == "__main__":
    main()
