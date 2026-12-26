"""Anonymous acquisition. The calibration itself only reads verified local inputs."""

import datetime as dt
import hashlib
import json
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
PERIODS = [(dt.date(2023, 3, 17), 245), (dt.date(2023, 12, 15), 70)]
BASE = {
    "igs_satellite_metadata.snx": "https://files.igs.org/pub/station/general/igs_satellite_metadata.snx",
    "c04": "https://hpiers.obspm.fr/iers/eop/eopc04/eopc04.1962-now",
    "Kp_ap_Ap_SN_F107_since_1932.txt": "https://kp.gfz.de/app/files/Kp_ap_Ap_SN_F107_since_1932.txt",
}


CAPTURES = {
    "20230318005438.tle": "https://web.archive.org/web/20230318005438id_/https://celestrak.org/NORAD/elements/gp.php?GROUP=galileo&FORMAT=tle",
    "20230318005450.tle": "https://web.archive.org/web/20230318005450id_/https://celestrak.org/NORAD/elements/gp.php?GROUP=glo-ops&FORMAT=tle",
    "20230318005608.tle": "https://web.archive.org/web/20230318005608id_/https://celestrak.org/NORAD/elements/gp.php?GROUP=gps-ops&FORMAT=tle",
    "20230421212559.tle": "https://web.archive.org/web/20230421212559id_/http://celestrak.org/NORAD/elements/geo.txt",
    "20230430213134.tle": "https://web.archive.org/web/20230430213134id_/http://celestrak.org/NORAD/elements/glo-ops.txt",
    "20230531111547.tle": "https://web.archive.org/web/20230531111547id_/http://celestrak.org/NORAD/elements/geo.txt",
    "20230727161248.tle": "https://web.archive.org/web/20230727161248id_/https://celestrak.org/NORAD/elements/gp.php?GROUP=glo-ops&FORMAT=tle",
    "20230727161729.tle": "https://web.archive.org/web/20230727161729id_/https://celestrak.org/NORAD/elements/gp.php?GROUP=gps-ops&FORMAT=tle",
    "20231008211752.tle": "https://web.archive.org/web/20231008211752id_/http://celestrak.org/NORAD/elements/galileo.txt",
    "20231117032021.tle": "https://web.archive.org/web/20231117032021id_/http://celestrak.org/NORAD/elements/galileo.txt",
    "20231212115812.tle": "https://web.archive.org/web/20231212115812id_/http://celestrak.org/NORAD/elements/gp.php?FORMAT=tle&GROUP=glo-ops",
    "20240106132901.tle": "https://web.archive.org/web/20240106132901id_/http://celestrak.org/NORAD/elements/glo-ops.txt",
}


def capture_sets(path, sats):
    geo = {n for group, _, n in sats.values() if group == "beidou_geo"}
    lines = path.read_bytes().splitlines()
    if not lines or len(lines) % 3:
        raise ValueError(f"Invalid capture: {path.name}")
    for a, b in zip(lines[1::3], lines[2::3]):
        if (
            not a.startswith(b"1 ")
            or not b.startswith(b"2 ")
            or len(a) != 69
            or len(b) != 69
        ):
            raise ValueError(f"Invalid capture record: {path.name}")
        if not CAPTURES[path.name].endswith("/geo.txt") or int(a[2:7]) in geo:
            yield a, b


def extra_history(root, sats):
    # Some captured sets predate the first day or belong to excluded satellites.
    selected = {n for _, _, n in sats.values()}
    for name in CAPTURES:
        for a, _ in capture_sets(root / name, sats):
            date = dt.date(2000 + int(a[18:20]), 1, 1) + dt.timedelta(
                days=int(a[20:23]) - 1
            )
            n = int(a[2:7])
            if (
                not any(
                    start <= date < start + dt.timedelta(days=days)
                    for start, days in PERIODS
                )
                or n not in selected
            ):
                t = date - dt.timedelta(days=1)
                end = date + dt.timedelta(days=1)
                yield (
                    f"check-{n}-{date:%Y%j}.json",
                    (
                        f"https://satdb.ethz.ch/api/satellitedata/?norad-id={n}"
                        f"&start-datetime={t:%Y%m%d}T0000&end-datetime={end:%Y%m%d}T0000&without-frequency-data=True"
                    ),
                )


def fidelity(root, sats):
    archive = {}
    for name in dict([*history(sats), *extra_history(root, sats)]):
        for row in json.loads((root / name).read_bytes())["results"]:
            _, a, b = row["norad_str"].encode().splitlines()
            archive.setdefault((a[2:7], a[18:32], a[64:68]), set()).add((a, b))
    results = {}
    for name in CAPTURES:
        counts = {"identical": 0, "differing": 0, "absent": 0, "revolution_only": 0}
        for a, b in capture_sets(root / name, sats):
            pairs = archive.get((a[2:7], a[18:32], a[64:68]))
            status = (
                "absent"
                if not pairs
                else "identical"
                if (a, b) in pairs
                else "differing"
            )
            counts[status] += 1
            if status == "differing" and any(
                x == a and y[:63] == b[:63] for x, y in pairs
            ):
                counts["revolution_only"] += 1
        results[name] = counts
    return results


def products():
    for start, days in PERIODS:
        for i in range(days):
            date = start + dt.timedelta(days=i)
            week = (date - dt.date(1980, 1, 6)).days // 7
            name = f"GBM0MGXRAP_{date:%Y%j}0000_01D_05M_ORB.SP3.gz"
            esa = name.replace("GBM0MGXRAP", "ESA0MGNFIN")
            yield (
                esa,
                f"https://navigation-office.esa.int/products/gnss-products/{week}/{esa}",
            )
            yield (
                name,
                f"ftp://ftp.gfz-potsdam.de/pub/GNSS/products/mgex/{week}_IGS20/{name}",
            )
            # Available independent final products used only for an inter-centre check.
            if (
                2023076 <= int(date.strftime("%Y%j")) <= 2023082
                or 2023182 <= int(date.strftime("%Y%j")) <= 2023210
                or int(date.strftime("%Y%j")) == 2023349
                or 2024001 <= int(date.strftime("%Y%j")) <= 2024012
            ):
                wum = name.replace("GBM0MGXRAP", "WUM0MGXFIN")
                yield wum, f"ftp://igs.gnsswhu.cn/pub/gps/products/mgex/{week}/{wum}"


def population(sinex):
    def rows(section):
        body = sinex.split("+" + section)[1].split("-" + section)[0]
        return [s.split() for s in body.splitlines() if s.startswith(" ") and s.strip()]

    ids = {s: (n, b) for s, _, n, b, *_ in rows("SATELLITE/IDENTIFIER")}
    selected = {}
    for svn, first, last, prn, *_ in rows("SATELLITE/PRN"):
        if first > "2023:076:00000" or (last[0] != "0" and last < "2024:054:00000"):
            continue
        norad, block = ids[svn]
        group = {"G": "gps_meo", "E": "galileo_meo", "R": "glonass_meo"}.get(prn[0])
        if block.startswith("BDS-3M"):
            group = "beidou_meo"
        if block in ("BDS-2G", "BDS-3G") and prn in (
            "C01",
            "C02",
            "C03",
            "C04",
            "C05",
            "C59",
            "C60",
            "C61",
            "C62",
        ):
            group = "beidou_geo"
        if group and prn not in ("E14", "E18"):
            assert prn not in selected and svn[0] == prn[0] and norad.isdigit()
            selected[prn] = [group, svn, int(norad)]
    return dict(sorted(selected.items()))


def history(selected):
    for _, _, norad in selected.values():
        for start, days in [
            (PERIODS[0][0], 105),
            (dt.date(2023, 7, 1), 140),
            PERIODS[1],
        ]:
            end = start + dt.timedelta(days=days)
            url = (
                f"https://satdb.ethz.ch/api/satellitedata/?norad-id={norad}"
                f"&start-datetime={start:%Y%m%d}T0000&end-datetime={end:%Y%m%d}T0000"
                "&without-frequency-data=True"
            )
            yield f"{norad}-{start:%Y%j}.json", url


def download(cache, item):
    name, url = item
    path = cache / name
    if not path.exists():
        tmp = path.with_suffix(".part")
        subprocess.run(
            [
                "curl",
                "-fsSL",
                "--retry",
                "3",
                "--max-time",
                "240",
                "--connect-timeout",
                "20",
                "-o",
                tmp,
                url,
            ],
            check=True,
        )
        tmp.replace(path)
        print(name, flush=True)
    if name.endswith(".json"):
        assert json.loads(path.read_bytes())["next"] is None, name


def snapshot(path):
    """Only pin the consumed subset of feeds which change every day."""
    if path.name == "igs_satellite_metadata.snx":
        return json.dumps(population(path.read_text()), sort_keys=True).encode()
    if path.name in ("c04", "Kp_ap_Ap_SN_F107_since_1932.txt"):
        return b"".join(
            row
            for row in path.read_bytes().splitlines(keepends=True)
            if row.startswith((b"2023 ", b"2024 "))
            or (path.name == "c04" and row.startswith(b"#"))
        )
    return path.read_bytes()


def inputs(root):
    sats = population((root / "igs_satellite_metadata.snx").read_text())
    return dict(
        [
            *BASE.items(),
            *products(),
            *history(sats),
            *CAPTURES.items(),
            *extra_history(root, sats),
        ]
    )


def verified(root):
    manifest = (HERE / "sha256.txt").read_bytes()
    expected = inputs(root)
    for row in manifest.decode().splitlines():
        digest, name, url = row.split()
        if expected.pop(name, None) != url:
            raise ValueError(f"Unexpected source: {name}")
        data = snapshot(root / name)
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(f"Source checksum mismatch: {name}")
    if expected:
        raise ValueError(f"Unpinned sources: {list(expected)}")
    return hashlib.sha256(manifest).hexdigest()


def cache_dir():
    root = Path(sys.argv[1]).expanduser().resolve()
    if root.is_relative_to(HERE.parents[3]):
        sys.exit("Use a cache outside the repository")
    return root


if __name__ == "__main__":
    root = cache_dir()
    root.mkdir(exist_ok=True, parents=True)
    items = [
        line.split()[1:] for line in (HERE / "sha256.txt").read_text().splitlines()
    ]
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(lambda item: download(root, item), items))
    print(verified(root))
