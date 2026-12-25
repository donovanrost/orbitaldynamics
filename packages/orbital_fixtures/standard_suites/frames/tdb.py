"""PyERFA daily comparisons. Pass --daily to stream all rows as JSON lines."""
from datetime import date
import json
from pathlib import Path
import sys

import erfa
import numpy as np

assert erfa.__version__ == "2.0.1.5" and erfa.version.erfa_version == "2.0.1"
origin = date(2000, 1, 1)
days = np.arange((date(1900, 1, 1) - origin).days, (date(2101, 1, 1) - origin).days)
seconds = days * 86400 - 43200
jd = 2451544.5 + days
# Vary UT1 independently to cover the diurnal term, including both hemispheres.
ut = (np.arange(len(days)) * 37 % 997) / 997
sites = [(0.0, 6378.137, 0.0), (-1.9, 4900.0, -4060.0), (2.7, 900.0, 6290.0)]
geo = erfa.dtdb(jd, 0, 0, 0, 0, 0)
local = [erfa.dtdb(jd, 0, ut, *site) for site in sites]


def offset(pair):
    return ((pair[0] - jd) + pair[1]) * 86400


tcg = offset(erfa.tttcg(jd, 0))
tcb = offset(erfa.tdbtcb(*erfa.tttdb(jd, 0, geo)))


def row(i):
    return [int(seconds[i]), float(ut[i]), float(geo[i]), *[float(x[i]) for x in local],
            float(tcg[i]), float(tcb[i])]


if "--daily" in sys.argv:
    for i in range(len(days)):
        print(json.dumps(row(i)))
else:
    # Sample all seasons, endpoints and measured Circular 179 maxima.
    indices = set(range(0, len(days), 317)) | {len(days) - 1}
    indices.update(i for i, s in enumerate(seconds) if s in {729518400, 729604800})
    rows = [row(i) for i in sorted(indices)]
    Path(__file__).with_name("tdb.json").write_text(
        json.dumps({"sites": sites, "rows": rows}, separators=(",", ":")) + "\n")
