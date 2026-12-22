"""Regenerate with uv run --no-project --with pyerfa==2.0.1.5 dev/leap_reference.py."""
import datetime as dt
import json
from pathlib import Path

import erfa
import numpy as np

baseline = erfa.leap_seconds.get()
future = np.append(baseline, np.array([(2027, 7, 38.)], dtype=baseline.dtype))
cases = []
for table, midnight in [(future, dt.datetime(2027, 7, 1)),
                        (baseline[:-1], dt.datetime(2017, 1, 1))]:
    erfa.leap_seconds.set(table)
    for delta in [-86400, -0.5, -1e-6, 0, 1e-6, 0.5, 86400]:
        date = midnight + dt.timedelta(seconds=delta)
        utc = erfa.dtf2d("UTC", *date.timetuple()[:5], date.second + date.microsecond / 1e6)
        day, fraction = erfa.utctai(*utc)
        tai = (day - 2451545) * 86400 + fraction * 86400
        cases.append(dict(year=midnight.year, delta=delta, tai=float(tai)))
    if table is future:
        for delta in [-1, -0.5, -1e-6]:
            utc = erfa.taiutc(2400000.5 + 61587, (38 + delta) / 86400)
            year, month, day, hms = erfa.d2dtf("UTC", 6, *utc)
            assert tuple(hms.tolist()[:3]) == (23, 59, 60)
            cases.append(dict(year=2027, leap=True, tai=float((61587 - 51544.5)*86400 + 38 + delta)))
Path("test/fixtures/leap_reference.json").write_text(json.dumps(cases, indent=2) + "\n")
