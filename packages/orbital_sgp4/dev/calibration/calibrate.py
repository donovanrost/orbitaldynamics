"""Replay the pinned comparison from disk. Run from orbital_sgp4."""

import datetime as dt
import json
import subprocess
import tempfile
from pathlib import Path

from sources import HERE, PERIODS, cache_dir, snapshot, verified


def sets(root, norad, dates, start, days):
    result = {}
    for date in dates:
        data = json.loads((root / f"{norad}-{date}.json").read_bytes())
        if data["next"]:
            raise ValueError("Incomplete archive page")
        for row in data["results"]:
            _, a, b = row["norad_str"].splitlines()
            for line in (a, b):
                checksum = sum(
                    int(c) if c.isdigit() else int(c == "-") for c in line[:-1]
                )
                if (
                    len(line) != 69
                    or int(line[2:7]) != norad
                    or checksum % 10 != int(line[-1])
                ):
                    raise ValueError(f"Bad TLE for {norad}")
            key = a[18:32], a[64:68]
            epoch = dt.datetime(2000 + int(a[18:20]), 1, 1) + dt.timedelta(
                days=float(a[20:32]) - 1, seconds=18
            )
            if not start <= epoch.date() < start + dt.timedelta(days=days):
                continue
            pair = a + "\n" + b
            if result.setdefault(key, pair) != pair:
                raise ValueError(f"Conflicting elements for {norad}, {key}")
    return [result[key] for key in sorted(result)]


def jobs(root, sats, names):
    for (start, days), dates in zip(PERIODS, [[2023076, 2023182], [2023349]]):
        labels = {(start + dt.timedelta(days=i)).strftime("%Y%j") for i in range(days)}
        truth = sorted(n for n in names if n.endswith(".SP3.gz") and n[11:18] in labels)
        objects = {
            p: {"group": g, "norad": n, "sets": sets(root, n, dates, start, days)}
            for p, (g, _, n) in sats.items()
        }
        checks = [n for n in truth if n.startswith("WUM")]
        yield {
            "start": str(start),
            "days": days,
            "objects": objects,
            "checks": checks,
            "truth": [n for n in truth if n not in checks],
        }


def measure(root, work, sats, names):
    (work / "c04").write_bytes(snapshot(root / "c04"))
    (work / "jobs.json").write_text(json.dumps(list(jobs(root, sats, names))))
    subprocess.run(
        ["mix", "run", "dev/calibration/run.exs", root, work],
        cwd=HERE.parents[1],
        check=True,
    )


if __name__ == "__main__":
    from report import publish

    root = cache_dir()
    digest = verified(root)
    sats = json.loads(snapshot(root / "igs_satellite_metadata.snx"))
    names = [row.split()[1] for row in (HERE / "sha256.txt").read_text().splitlines()]
    with tempfile.TemporaryDirectory(dir=root) as tmp:
        work = Path(tmp)
        measure(root, work, sats, names)
        publish(root, work, sats, digest)
