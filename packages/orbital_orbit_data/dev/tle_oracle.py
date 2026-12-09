"""Regenerate the offline oracle with python-sgp4 2.25's Vallado C++ decoder."""
import hashlib
import json
import math
from importlib.metadata import version
from pathlib import Path

from sgp4.api import Satrec

root = Path(__file__).resolve().parents[1] / "test/fixtures/tle"
source = (root / "SGP4-VER.TLE").read_bytes()
assert version("sgp4") == "2.25"
assert hashlib.sha256(source).hexdigest() == "d246d1d9d768ace445a38a965713fa9ba52d80fd8a41a0502ff83d7acffe2881"
lines = iter(line for line in source.decode("ascii").splitlines() if line.startswith(("1 ", "2 ")))
rows = []
rev_per_day = 1440 / (2 * math.pi)
for first, second in zip(lines, lines):
    sat = Satrec.twoline2rv(first[:69], second[:69])
    designator = sat.intldesg.strip()
    if designator:
        yy = int(designator[:2])
        designator = f"{(1900 if yy >= 57 else 2000) + yy}-{designator[2:]}"
    # Reverse the decoder's unit conversions, retaining published decimal precision.
    rows.append(dict(catalog_number=sat.satnum, international_designator=designator or None,
                     classification=sat.classification, ephemeris_type=sat.ephtype,
                     element_set_number=sat.elnum, revolution_number=sat.revnum,
                     inclination_deg=round(math.degrees(sat.inclo), 4),
                     raan_deg=round(math.degrees(sat.nodeo), 4),
                     eccentricity=round(sat.ecco, 7),
                     argument_of_perigee_deg=round(math.degrees(sat.argpo), 4),
                     mean_anomaly_deg=round(math.degrees(sat.mo), 4),
                     mean_motion_rev_per_day=round(sat.no_kozai * rev_per_day, 8),
                     mean_motion_dot_over_2=round(sat.ndot * rev_per_day * 1440, 8),
                     mean_motion_ddot_over_6=float(f"{sat.nddot * rev_per_day * 1440**2:.5g}"),
                     bstar=float(f"{sat.bstar:.5g}"),
                     seconds_since_j2000=((sat.jdsatepoch - 2451545) + sat.jdsatepochF) * 86400))
(root / "vallado.json").write_text(json.dumps(rows, indent=2) + "\n")
