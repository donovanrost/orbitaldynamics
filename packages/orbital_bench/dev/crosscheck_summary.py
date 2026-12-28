"""Summarize cross-optical, crosscheck and cross-alarms rows in recorder order."""

import csv
import sys
from collections import Counter, defaultdict

from verification_summary import wilson


def near_outage(row):
    return row["status"] == "Missing" and 361 <= int(row["since"]) <= 363


def optical(path):
    groups = defaultdict(Counter)
    with open(path, encoding="ascii") as stream:
        for row in csv.DictReader(stream, delimiter=" "):
            counts = groups[row["class"], row["cell"]]
            assert int(row["seed"]) == counts["n"]
            counts["n"] += 1
            for key in ("admitted", "miss", "bench"):
                counts[key] += int(row[key])
            counts[row["status"]] += 1
            counts["near_outage"] += near_outage(row)
    assert len(groups) == 88
    print("class cell bench admitted refused_CI misses per_trial_CI per_admission_CI missing near_outage")
    for key, counts in groups.items():
        n, a, m = (counts[k] for k in ("n", "admitted", "miss"))
        assert n == 16384
        print(*key, counts["bench"], a, wilson(n-a, n), m, wilson(m, n),
              wilson(m, a), counts["Missing"], counts["near_outage"])
    for profile in ("Precision", "Narrow"):
        for axis in "xyzd":
            levels = [0.5, 0.75, 0.9, 1, 1.01, 2, 4, 8, 32, 64]
            refused = [groups[profile, f"{axis}{x}"]["admitted"] == 0 for x in levels]
            first = next(x for x, ok in zip(levels, refused) if ok)
            sustained = next(x for i, x in enumerate(levels) if all(refused[i:]))
            print("threshold", profile, axis, first, sustained)


def closed(path):
    groups = defaultdict(list)
    with open(path, encoding="ascii") as stream:
        for row in csv.DictReader(stream, delimiter=" "):
            sample = groups[row["class"], row["cell"], row["paired"]]
            assert int(row["seed"]) == len(sample)
            sample.append(row)
    assert len(groups) == 130
    fields = ("admitted covered300 covered360 execute valid miss over checks angle speed "
              "unresolved ambiguous drift_checks drift_miss valid_holds rate_miss pose_miss "
              "lag_miss permissive coasts").split()
    print("class cell paired", *fields, "decision300 decision360 eligible300 admit_CI",
          "eligible360 execute_CI beyond_admitted interrupted near_outage status_counts")
    totals = defaultdict(Counter)
    for key, rows in groups.items():
        assert len(rows) == 256
        eligible = []
        for flag, result in (("eligible300", "admitted"), ("eligible360", "execute")):
            selected = [r for r in rows if int(r[flag])]
            eligible.extend([len(selected), wilson(sum(int(r[result]) for r in selected),
                                                   len(selected))])
        beyond = sum(int(r["admitted"]) and int(r["residual"]) > 6000000 for r in rows)
        interrupted = sum(int(r["execute"]) and r["status"] not in ("Checked", "Coast")
                          for r in rows)
        print(*key, *(sum(int(r[k]) for r in rows) for k in fields),
              *(dict(Counter(r[k] for r in rows)) for k in ("decision300", "decision360")),
              *eligible, beyond, interrupted, sum(map(near_outage, rows)),
              dict(Counter(r["status"] for r in rows)))
        name = key[1]
        if name not in ("mask", "blind", "datum", "noise") and not name.startswith("step1.01"):
            total = totals[key[0], key[2]]
            for field in fields:
                total[field] += sum(int(r[field]) for r in rows)
            total["beyond_admitted"] += beyond
            total["interrupted"] += interrupted
        if name.startswith("step"):
            onset = int(name.split("-")[1])
            end = 310 if onset == 305 else 370 if onset == 365 else 360
            latency = [int(r["since"]) - onset for r in rows
                       if r["status"] in ("Jump", "Rolling") and int(r["since"]) > onset]
            jumps = [int(r["jump"]) / 1e6 for r in rows]
            print("detection", *key, min(jumps), max(jumps), "first/four/end/ever",
                  *(sum(t <= bound for t in latency) for bound in (1, 4, end-onset, 370-onset)),
                  "latency", dict(sorted(Counter(latency).items())))
    for key, sums in totals.items():
        print("verdict exposures", *key, dict(sums))


def alarms(path):
    groups = defaultdict(Counter)
    with open(path, encoding="ascii") as stream:
        for row in csv.DictReader(stream, delimiter=" "):
            counts = groups[row["class"]]
            assert row["cell"] == "monitor" and counts["n"] == int(row["seed"])
            counts["n"] += 1
            if int(row["admitted"]):
                counts["admitted"] += 1
                counts[row["status"]] += 1
    assert set(groups) == {"Precision", "Narrow"}
    for profile, counts in groups.items():
        assert counts["n"] == 16384
        n = counts["admitted"]
        for status in ("Jump", "Rolling", "Missing", "Malformed"):
            print("nominal alarms", profile, status, counts[status], n, wilson(counts[status], n))


if __name__ == "__main__":
    optical(sys.argv[1])
    closed(sys.argv[2])
    alarms(sys.argv[3])
