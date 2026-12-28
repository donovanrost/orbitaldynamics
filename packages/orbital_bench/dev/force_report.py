"""Rank the registered fields using the force stream and three resource runs.

Run the allocation, regression and closed-image checks independently.
Each timing log contains a NAV_TIME run followed by a NAV_FIELDS run.
"""
from math import isfinite
from pathlib import Path
from statistics import median
from sys import argv

# The all-zonal 20/0 row is an attribution diagnostic.
LEVELS = ["K0", "2/0", "3/0", "4/0", "6/0", None,
          "2/2", "3/3", "4/4", "6/6", "8/8", "12/12", "16/16", "20/20"]
MODES = ["copy", "predict", "correct", "mixed", "start", "end"]


def timings(path):
    key = "K0"
    result = {}
    for line in Path(path).read_text().splitlines():
        name, *rest = line.split()
        if name in ("field", "bias"):
            key = "/".join(rest[:2])
            if name == "bias":
                key += "G"
            else:
                assert max(map(int, rest[-2:])) <= 1024
        elif name == "G" and not rest:
            key = "K0G"
        elif name in MODES:
            assert (key, name) not in result
            value = float(rest[3])
            assert isfinite(value) and value > 0
            result[key, name] = value
    return result


def main():
    _, scores, a, b, c = argv
    runs = list(map(timings, (a, b, c)))
    peaks = {}
    for line in Path(scores).read_text().splitlines():
        arc, name, *data = line.split()
        key = (int(arc), name)
        assert key not in peaks
        peaks[key] = list(map(float, data))
        assert all(map(isfinite, peaks[key]))

    def worst(name, level):
        rows = [peaks[i, f"{name}{level}"] for i in range(4)]
        return [max(row[k] for row in rows) for k in range(3, 6)]

    winners = []
    print("field fixed direct transport frame alpha", *MODES, "rank pass")
    for level, name in enumerate(LEVELS):
        if name is None:
            continue
        _, fixed, alpha = worst("fixed", level)
        _, direct, _ = worst("ideal", level)
        frame, rate, accel = worst("transport", level)
        _, step, jump = worst("join", level)
        assert step <= .01 and jump <= .001
        for key in [name, name+"G"] if name in ("K0", "16/16", "20/20") else [name]:
            costs = [median(run[key, m] for run in runs) for m in MODES]
            _, predict, correct, mixed, _, _ = costs
            rank = mixed + correct/60
            ok = (fixed <= .20 and alpha <= .01 and rate <= .25 and frame <= 500
                  and accel <= .01 and predict <= 10000 and correct <= 20000 and mixed <= 200)
            print(key, fixed, direct, rate, frame, accel, *costs, rank, ok)
            if ok and key == name:
                winners.append((rank, peaks[0, f"check{level}"][2], name))
    print("cheapest eligible before link checks", min(winners)[2] if winners else "none")


if __name__ == "__main__":
    main()
