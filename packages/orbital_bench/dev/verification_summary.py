"""Summarize the registered optical and verified tables in recorder order."""

import csv
import itertools
import math
import statistics
import sys


def wilson(k, n):
    if not n:
        return "unavailable"
    z = 1.959963984540054
    p = k / n
    mid = p + z * z / (2 * n)
    half = z * math.sqrt((p * (1 - p) + z * z / (4 * n)) / n)
    return "..".join(f"{v / (1 + z*z/n):.6f}" for v in (mid - half, mid + half))


def groups(path, count, arms):
    seen = set()
    with open(path, encoding="ascii") as source:
        data = csv.DictReader(source, delimiter=" ")
        for name, rows in itertools.groupby(data, lambda row: row["cell"]):
            assert name not in seen
            seen.add(name)
            rows = list(rows)
            assert [(int(r["seed"]), int(r.get("paired", 0))) for r in rows] == list(
                itertools.product(range(count), range(arms))
            )
            yield name, rows


def optical(path):
    print("cell admitted misses Wilson_miss max_residual max_alignment max_site_error (µas)")
    for name, rows in groups(path, 16384, 1):
        admitted = [r for r in rows if int(r["admitted"])]
        misses = sum(int(r["miss"]) for r in admitted)
        print(name, len(admitted), misses, wilson(misses, len(admitted)),
              *(max(int(r[key]) for r in rows) for key in ("residual", "alignment", "field")))


def closed_loop(path):
    keys = ("optical gyro covered360 ape knowledge360 tracking360 eligible execute "
            "valid miss over checks angle speed unresolved ambiguous drift_checks drift_miss "
            "valid_holds rate_miss pose_miss lag_miss permissive").split()
    print("cell paired", *keys, "outside_k360 outside_grant360 first_bad_seed "
          "Wilson_execute median_E median_ake360 median_max_adev1/128/1024")
    for name, rows in groups(path, 256, 2):
        for arm in range(2):
            sample = rows[arm::2]
            sums = {key: sum(int(r[key]) for r in sample) for key in keys}
            covered = [r for r in sample if int(r["covered360"])]
            eligible = sums["eligible"]
            successes = sums["execute"] - sums["permissive"]
            first = next((r["seed"] for r in sample if any(int(r[key]) for key in
                          ("miss", "over", "angle", "speed", "unresolved", "permissive",
                           "drift_miss", "rate_miss", "pose_miss"))), "-")
            print(name, arm, *sums.values(),
                  sum(int(r["ake360"]) > int(r["k360"]) for r in covered),
                  sum(int(r["ake360"]) > 15000 for r in covered), first,
                  wilson(successes, eligible),
                  statistics.median(sum(int(r[k]) for k in ("x", "wt", "growth"))
                                    for r in covered) if covered else "-",
                  statistics.median(int(r["ake360"]) for r in covered) if covered else "-",
                  *(statistics.median(int(r[k]) for r in sample) / 1e6
                    for k in ("adev1", "adev128", "adev1024")))


if __name__ == "__main__":
    optical(sys.argv[1])
    closed_loop(sys.argv[2])
