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
    if "permissive" in rows[0]:
        good = total("execute") - total("permissive")
        size = total("eligible")
        lo, hi = wilson(good, size)
        print(f" eligible executes={good}/{size} [{lo:.4f},{hi:.4f}]", end="")
        gates["availability"] = lo >= .95
        gates["safe"] = not total("permissive")
        gates["resolved"] = not (total("unresolved") or total("ambiguous"))
    else:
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
    if "permissive" in rows[0]:
        print(" exposure and assumptions", {k: total(k) for k in (
            "gap_k", "gap_grant", "valid_holds", "rate_miss", "pose_miss",
            "settled", "lag_miss", "permissive")})
        print(" peak gap rate error", max(r["gap_rate"] for r in rows))
        print(" first failures", {key: next(((r["seed"], r[key]) for r in rows
              if r[key] != skip), None) for key, skip in (
              ("first_window", 999), ("first_drift", 999), ("permissive", 0))})
        print(" median/p95/max", {k: (median(r[k] for r in rows), p95(k),
              max(r[k] for r in rows)) for k in
              ("acquired", "enabled", "reset_valid", "reset_active", "recovered", "active")})
        for epoch in ("300", "360"):
            sample = [r for r in rows if r["covered"+epoch]]
            if sample:
                print(" sampled ratios median/max", epoch, {
                    key: (median(r[key+epoch] for r in sample)/1e6,
                          max(r[key+epoch] for r in sample)/1e6)
                    for key in ("ratio_w", "ratio_v", "ratio_e")})
    return gates


def main():
    cells = defaultdict(list)
    for row in csv.DictReader(sys.stdin, delimiter=" "):
        cell = row.pop("cell")
        group = row.pop("design", ""), row.pop("damping", ""), row.pop("paired")
        cells[group, cell].append({k: int(v) for k, v in row.items()})
    for arm in sorted({a for a, _ in cells}):
        design, damping, paired = arm
        print("Design", design, "damping", damping, "paired", paired)
        results = {c: summarize(c, rows) for (a, c), rows in cells.items() if a == arm}
        if design:
            assert len(results) == (46 if design == "L" else 45)
            failures = {k: [name for name, gates in results.items() if gates[k] is False]
                        for k in ("angle", "speed", "safe", "resolved")}
            print("failed stress gates", failures)
            nominal = all(results["nominal"].values())
            drift = all(results[c]["drift_miss"] for c in ("dropout", "delayed_dropout"))
            print("nominal", nominal, "dropout", drift, "stress", not any(failures.values()))
        for key in results["nominal"]:
            changes = []
            for low in [c for c in results if c.endswith("-")] + ["period"]:
                levels = (["nominal", "period2", "period4"] if low == "period"
                          else [low, "nominal", low[:-1]+"+"])
                if ((design in ("S", "L") and low in ("white-", "alignment-", "spatial-"))
                        or (design == "L" and low in ("gm-", "arw-"))):
                    levels[:2] = reversed(levels[:2])
                if design == "L" and low == "walk-":
                    levels.insert(2, "walk-mid")
                for a, b in zip(levels, levels[1:]):
                    x, y = results[a][key], results[b][key]
                    if x != y:
                        changes.append((a, b, x, y))
            print("brackets", key, changes or "no crossing within range")


if __name__ == "__main__":
    main()
