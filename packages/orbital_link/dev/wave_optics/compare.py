"""Reduce raw CLI runs in a directory to a paired comparison on stdout."""
import csv
import math
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).parent
DB = 10 / math.log(10)
PANELS = ("10", "30", "90", "strong")


def read(path):
    by_case = defaultdict(lambda: defaultdict(list))
    with path.open() as src:
        args = next(src).split()
        for row in csv.DictReader(src):
            key = (row.pop("w"), row.pop("mode"))
            index = int(row.pop("draw"))
            for name, value in row.items():
                if value:
                    assert len(by_case[key][name]) == index
                    by_case[key][name].append(float(value))
    assert len(by_case) == 60 and all(
        len(series) == int(args[4])
        for fields in by_case.values() for series in fields.values()
    )
    return by_case


def mean(x):
    return sum(x) / len(x)


def contrast(*terms):
    """Log ratio of arithmetic means and delta-method paired SE in dB."""
    n = min(len(x) for _, x in terms)
    avg = [mean(x[:n]) for _, x in terms]
    db = sum(sign * math.log(m) for (sign, _), m in zip(terms, avg))
    residual = [0.] * n
    for (sign, x), m in zip(terms, avg):
        for i in range(n):
            residual[i] += sign * (x[i] / m - 1)
    return DB * db, DB * math.sqrt(sum(r*r for r in residual) / (n * (n-1)))


def si(x):
    m = mean(x)
    return sum((v / m - 1)**2 for v in x) / (len(x)-1)


def compare(ref, runs):
    key = ref["w"], ref["mode"]
    base = runs["base"][key]
    ww = base["ww"]
    gg = base["gg"]
    values = dict(ref)

    def add(label, *terms):
        d, se = contrast(*terms)
        values[label + "_db"] = d
        values[label + "_se_db"] = se
        return d, se

    assert len(ww) == 1536
    db, se = add("baseline", (1, ww))
    ordered = sorted(ww)
    values.update(si=si(ww), reading_band_db=0.3,
                  p01_low_db=DB * math.log(ordered[7]/mean(ww)),
                  p01_high_db=DB * math.log(ordered[23]/mean(ww)),
                  p01_over_mean=ordered[(len(ww)-1)//100]/mean(ww),
                  p001_over_mean=ordered[(len(ww)-1)//1000]/mean(ww))
    if ref["paper_db"]:
        diff = db - float(ref["paper_db"])
        values.update(residual_db=diff, in_band=int(abs(diff) <= .3),
                      overlaps=int(abs(diff) <= .3 + 2 * se))
    else:
        values.update(residual_db="", in_band="", overlaps="")
    add("relative_perfect", (1, ww), (-1, runs["base"][key[0], "perfect"]["ww"]))
    collapsed, _ = add("collapse", (1, gg))
    values["collapse_minus_library_db"] = collapsed - float(ref["library_db"])
    if key[1] == "tt":
        for mode in ("disk", "z"):
            add(mode, (1, runs["base"][key[0], mode]["ww"]), (-1, ww))
    add("target", (1, base["wg"]), (-1, gg))
    add("beacon", (1, base["gw"]), (-1, gg))
    add("interaction", (1, ww), (1, gg), (-1, base["gw"]), (-1, base["wg"]))
    add("net", (1, ww), (-1, gg))
    # The difference of disjoint halves checks Monte Carlo repeatability.
    n = len(ww) // 2
    add("halves", (1, ww[:n]), (-1, ww[n:]))
    for name, data in runs.items():
        if name == "base":
            continue
        other = data[key]
        if name == "forward":
            add("finite", (1, other["finite"]), (-1, other["ww"]))
            values["finite_si"] = si(other["finite"])
            for crop in ("half", "quarter", "eighth"):
                add(crop, (1, other[crop]), (-1, other["finite"]))
                values[crop + "_si"] = si(other[crop])
        elif name in {"crop", "crop8"}:
            # Same parent screens, two independently guarded propagation widths.
            wide = runs["wide8" if name == "crop8" else "wide"][key]
            add(name, (1, wide["ww"]), (-1, other["ww"]))
            add(name + "_collapse", (1, wide["gg"]), (-1, other["gg"]))
        elif name in {"wide", "wide8", "large", "lattice", "pixel"}:
            # Independent seeds and unequal counts. Use both complete samples.
            reference = runs["coarse"][key]["ww"] if name == "wide8" else ww
            left, left_se = contrast((1, other["ww"]))
            right, right_se = contrast((1, reference))
            values[name + "_db"] = left - right
            values[name + "_se_db"] = math.hypot(left_se, right_se)
            values[name + "_si"] = si(other["ww"])
            if name in {"wide", "wide8", "large"}:
                anchor, anchor_se = contrast((1, other["gg"]))
                values[name + "_collapse_minus_library_db"] = anchor - float(ref["library_db"])
                values[name + "_collapse_se_db"] = anchor_se
        else:
            add(name, (1, other["ww"]), (-1, ww))
            values[name + "_si"] = si(other["ww"])
            if name in {"fine", "coarse"}:
                add(name + "_collapse", (1, other["gg"]), (-1, gg))
    # Carry unresolved sampling shifts separately from stochastic error.
    shifts = [abs(values[name + "_db"]) for name in ("fine", "wide", "deep", "large", "halves", "crop", "crop8")
              if name + "_db" in values and
              abs(values[name + "_db"]) > max(.05, 2 * values[name + "_se_db"])]
    values["sensitivity_allowance_db"] = max(shifts, default=0.)
    values["expanded_half_width_db"] = 2 * se + values["sensitivity_allowance_db"]
    return {k: round(v, 6) if isinstance(v, float) else v for k, v in values.items()}


def main(directory):
    with (ROOT / "reference.csv").open() as src:
        refs = list(csv.DictReader(src))
    perfect = {(r["panel"], r["w"]): float(r["paper_db"])
               for r in refs if r["mode"] == "perfect"}
    for r in refs:
        r["paper_relative_perfect_db"] = (round(float(r["paper_db"]) - perfect[r["panel"], r["w"]], 3)
                                          if r["paper_db"] else "")
    rows = []
    for panel in PANELS:
        runs = {p.stem.split("-", 1)[1]: read(p)
                for p in sorted(directory.glob(panel + "-*.csv"))}
        for ref in refs:
            if ref["panel"] == panel:
                rows.append(compare(ref, runs))
    writer = csv.DictWriter(sys.stdout, dict.fromkeys(k for r in rows for k in r))
    writer.writeheader()
    writer.writerows(rows)


if __name__ == "__main__":
    main(Path(sys.argv[1]))
