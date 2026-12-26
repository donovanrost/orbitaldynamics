"""Equal-satellite second moments and a crossed satellite / week bootstrap."""

import datetime as dt
import json
import math

import numpy as np

from sources import HERE, PERIODS, snapshot, fidelity

DAYS = [*range(-7, 0), *range(1, 8)]
ROW = np.dtype([("id", "<i4"), ("day", "<i4"), ("rtn", "<3f8")])
RULE = HERE.parents[2] / "orbital_astro/priv/gp_rtn_rms.json"


def rounded(a):
    return np.round(a, 9).tolist()


def bootstrap(blocks, seed):
    # blocks[satellite, week] contains N and sum of squared R,T,N errors.
    ns, nw, _ = blocks.shape
    rng = np.random.default_rng(seed)
    weeks = rng.multinomial(nw, np.full(nw, 1 / nw), size=2000)
    sats = rng.multinomial(ns, np.full(ns, 1 / ns), size=2000)
    sampled = np.einsum("rw,swk->rsk", weeks, blocks)
    counts = sampled[:, :, :1]
    mse = np.divide(
        sampled[:, :, 1:],
        counts,
        out=np.zeros_like(sampled[:, :, 1:]),
        where=counts > 0,
    )
    weight = sats * (counts[:, :, 0] > 0)
    valid = weight.sum(axis=1) > 0
    mean = np.einsum("rs,rsk->rk", weight, mse)[valid] / weight.sum(axis=1)[valid, None]
    return np.quantile(np.sqrt(mean), [0.025, 0.975], axis=0).T


def summary(samples, day, weeks, geo, seed):
    blocks, absolute, bias, n_sets = [], [], [], 0
    for elements, rows in samples:
        subset = rows[rows["day"] == day]
        if not len(subset):
            continue
        ids = subset["id"]
        n_sets += len(np.unique(ids))
        w = (elements[ids, 1] // 604800).astype(int)
        rtn = subset["rtn"]
        absolute.append(np.abs(rtn))
        bias.append(rtn.mean(axis=0))
        blocks.append(
            np.column_stack(
                [np.bincount(w, minlength=weeks)]
                + [np.bincount(w, x * x, minlength=weeks) for x in rtn.T]
            )
        )
    if not blocks:
        return {"supported": False, "n_samples": 0}
    blocks = np.asarray(blocks)
    occupied = int(np.count_nonzero(blocks[:, :, 0].sum(axis=0)))
    totals = blocks.sum(axis=1)
    moments = totals[:, 1:] / totals[:, :1]
    rms = np.sqrt(moments.mean(axis=0))
    tails = np.quantile(np.concatenate(absolute), [0.95, 0.99], axis=0)
    stats = {
        "n_samples": int(totals[:, 0].sum()),
        "n_element_sets": n_sets,
        "n_satellites": len(blocks),
        "n_weeks": occupied,
        "sigma_rtn_km": rounded(rms),
        "bias_km": rounded(np.mean(bias, axis=0)),
        "abs_p95_km": rounded(tails[0]),
        "abs_p99_km": rounded(tails[1]),
        "supported": bool(
            len(blocks) >= (3 if geo else 8) and n_sets >= 200 and occupied >= 8
        ),
    }
    stats["largest_mse_share"] = rounded(moments.max(axis=0) / moments.sum(axis=0))
    if seed is not None:
        if len(blocks) > 1:
            without = np.sqrt((moments.sum(axis=0) - moments) / (len(blocks) - 1))
            stats["loo_min_ratio"] = rounded((without / rms).min(axis=0))
            stats["stable"] = bool(((without >= rms / 2) & (without <= 2 * rms)).all())
        else:
            stats["stable"] = False
        stats["ci95_rtn_km"] = rounded(bootstrap(blocks, seed))
    return stats


def period_data(work, sats, period):
    start, days = PERIODS[period]
    directory = work / str(start)
    data = json.loads((directory / "results.json").read_text())
    groups, archive = {}, {}
    for prn, (group, _, _) in sats.items():
        elements = np.asarray(data["objects"][prn]).reshape(-1, 6)
        rows = np.fromfile(directory / (prn + ".bin"), dtype=ROW)
        delta = np.diff(elements[:, 1])
        gaps = np.diff(np.r_[0, elements[:, 1], days * 86400])
        archive[prn] = {
            "sets": len(elements),
            "near_pairs": int((delta < 1).sum()),
            "max_gap_days": round(float(gaps.max()) / 86400, 3),
            "samples": len(rows),
        }
        groups.setdefault(group, []).append((elements, rows))
    coverage = {}
    for ac in ("ESA", "GBM"):
        counts = {n[11:18]: v for n, v in data["products"].items() if n.startswith(ac)}
        coverage[ac] = {
            "files": len(counts),
            "empty": [n for n, v in counts.items() if not v[0]],
            "totals": np.sum(list(counts.values()), axis=0).tolist(),
        }
    return groups, {
        "archive": archive,
        "truth": coverage,
        "crosscheck": data["crosscheck"],
    }


def envelope(samples):
    # Only fit elements with at least one independent comparison inform the hull.
    a = np.concatenate([el[np.unique(rows["id"])] for el, rows in samples])
    return {
        "altitude_km": [math.floor(a[:, 2].min()) - 10, math.ceil(a[:, 3].max()) + 10],
        "eccentricity": [
            max(0, math.floor(a[:, 4].min() * 10000) - 1) / 10000,
            (math.ceil(a[:, 4].max() * 10000) + 1) / 10000,
        ],
        "inclination_deg": [
            max(0, math.floor(a[:, 5].min() * 10) - 1) / 10,
            (math.ceil(a[:, 5].max() * 10) + 1) / 10,
        ],
    }


def solar(root):
    indices = {}
    for line in snapshot(root / "Kp_ap_Ap_SN_F107_since_1932.txt").splitlines():
        row = line.split()
        indices[dt.date(*map(int, row[:3]))] = [float(row[-3]), int(row[-5])]
    for start, days in PERIODS:
        values = np.array([indices[start + dt.timedelta(days=i)] for i in range(days)])
        assert np.min(values) >= 0
        yield {
            "start": str(start),
            "end": str(start + dt.timedelta(days=days - 1)),
            "f107_ap_mean": rounded(values.mean(axis=0)),
            "f107_ap_max": values.max(axis=0).tolist(),
        }


def write(path, obj):
    path.write_text(json.dumps(obj, indent=2, allow_nan=False) + "\n")


def monthly(samples):
    start, days = PERIODS[0]
    months = np.array([(start + dt.timedelta(days=i)).month for i in range(days)])
    result = {}
    for day in (-1, 1, 3, 7):
        sums = {int(m): [] for m in np.unique(months)}
        for elements, rows in samples:
            selected = rows[rows["day"] == day]
            month = months[(elements[selected["id"], 1] // 86400).astype(int)]
            for m in np.unique(month):
                sums[m].append((selected["rtn"][month == m] ** 2).mean(axis=0))
        result[str(day)] = {
            str(m): {
                "n_satellites": len(v),
                "rms_km": rounded(np.sqrt(np.mean(v, axis=0))),
            }
            for m, v in sums.items()
            if v
        }
    return result


def publish(root, work, sats, digest):
    (a, fit), (b, test) = [period_data(work, sats, i) for i in range(2)]
    periods = list(solar(root))
    rule = json.loads((HERE / "polar.json").read_text())
    report = {
        "manifest_sha256": digest,
        "archive_fidelity": fidelity(root, sats),
        "periods": periods,
        "fit": fit,
        "holdout": test,
        "cells": {},
    }
    for k, group in enumerate(sorted(a)):
        geo = group == "beidou_geo"
        source = "GBM0MGXRAP" if geo else "ESA0MGNFIN"
        bins = []
        label = {
            "beidou_geo": "BDS-2/BDS-3 station-kept GEO",
            "beidou_meo": "BeiDou-3 MEO",
            "gps_meo": "GPS MEO",
            "galileo_meo": "Galileo MEO",
            "glonass_meo": "GLONASS MEO",
        }[group]
        coverage = (
            f"{label}, active navigation satellites in 2023–2024. Equal satellite mean squares, "
            "manoeuvres included. Transfer to debris, rocket bodies and SupGP unverified."
        )
        if geo:
            coverage += " One satellite dominates cross-track RMS (75–78% of fit mean square in the verified bins)."
        detail = {}
        report["cells"][group] = {
            "envelope": envelope(a[group]),
            "source": source,
            "coverage": coverage,
            "bins": detail,
            "monthly_fit": monthly(a[group]),
        }
        for day in DAYS:
            first = summary(a[group], day, 35, geo, 20230317 + 100 * k + day)
            second = summary(b[group], day, 10, geo, None)
            passed = (
                len(a[group]) >= (3 if geo else 12)
                and first["supported"]
                and second["supported"]
                and all(
                    low <= value <= high
                    for value, (low, high) in zip(
                        second["sigma_rtn_km"], first["ci95_rtn_km"]
                    )
                )
            )
            accepted = passed and first["stable"]
            detail[str(day)] = {
                "fit": first,
                "holdout": second,
                "side": [
                    "below" if v < lo else "above" if v > hi else "inside"
                    for v, (lo, hi) in zip(second["sigma_rtn_km"], first["ci95_rtn_km"])
                ],
                "passed_original": passed,
                "accepted": accepted,
            }
            if accepted:
                bins.append(
                    dict(
                        day=day,
                        **{
                            name: first[name]
                            for name in (
                                "sigma_rtn_km",
                                "ci95_rtn_km",
                                "n_satellites",
                                "n_element_sets",
                                "n_samples",
                            )
                        },
                    )
                )
        print(group, [entry["day"] for entry in bins], flush=True)
        if not bins:
            continue
        if all(b["day"] < 0 for b in bins):
            coverage += " Replay only. Adjacent unlisted ages are unsupported."
        rule["sources"][source] = (
            f"IGS {source} precise orbits vs USSF GP via CelesTrak and ETH Zurich Satellite Database"
        )
        calibration = {
            "product": source,
            "analysis_centre": "GFZ" if geo else "ESA",
            "fit": [periods[0]["start"], periods[0]["end"]],
            "holdout": [periods[1]["start"], periods[1]["end"]],
            "manifest_sha256": digest,
        }
        rule["cells"].append(
            dict(
                id=group,
                source=source,
                coverage=coverage,
                **envelope(a[group]),
                calibration=calibration,
                bins=bins,
            )
        )
    write(HERE / "population.json", sats)
    write(HERE / "statistics.json", report)
    write(RULE, rule)
    table = [
        "# Signed daily verification",
        "",
        (
            "Fit RMS [95% confidence interval] and held-out RMS in km. Arrows mark values below or above the interval. "
            "Counts are satellites, distinct sets and matched samples for fit / hold-out. "
            "Stable shows the outcome and minimum RMS ratio across axes when removing each fit satellite in turn."
        ),
        "",
    ]
    for group, cell in report["cells"].items():
        table.extend(
            [
                f"## {group}",
                "",
                "| Day | Counts | Radial | In-track | Cross-track | Stable | Ship |",
                "|---:|---|---|---|---|---|---|",
            ]
        )
        for day, item in cell["bins"].items():
            x, y = item["fit"], item["holdout"]
            counts = " / ".join(
                f"{s['n_satellites']}, {s['n_element_sets']}, {s['n_samples']}"
                for s in (x, y)
            )
            values = []
            for u, (lo, hi), v in zip(
                x["sigma_rtn_km"], x["ci95_rtn_km"], y["sigma_rtn_km"]
            ):
                arrow = "↓" if v < lo else "↑" if v > hi else ""
                values.append(f"{u:.4f} [{lo:.4f}, {hi:.4f}] / {v:.4f}{arrow}")
            table.append(
                "| "
                + " | ".join(
                    [
                        day,
                        counts,
                        *values,
                        ("yes" if x["stable"] else "no")
                        + f" ({min(x['loo_min_ratio']):.3f})",
                        "yes" if item["accepted"] else "no",
                    ]
                )
                + " |"
            )
        table.append("")
    (HERE / "verification.md").write_text("\n".join(table))
