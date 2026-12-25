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

# Compare split JDs relative to the civil midnight. d2dtf only identifies
# full leap seconds, so retain the quasi-day fraction for rubber seconds.
erfa.leap_seconds.set(baseline)
history = []
for y, m, _ in baseline:
    date = dt.date(int(y), int(m), 1)
    prior = date - dt.timedelta(days=1)
    if date > dt.date(1972, 1, 1):
        utc = erfa.dtf2d("UTC", *prior.timetuple()[:3], 23, 59, 60.5)
        tai = erfa.utctai(*utc)
        year, month, day, hms = erfa.d2dtf("UTC", 6, *erfa.taiutc(*tai))
        assert (year, month, day) == prior.timetuple()[:3]
        assert tuple(hms.tolist()) == (23, 59, 60, 500000)
        history.append([prior.isoformat(), 86400.5, float(tai[1]*86400)])
        continue
    points = [(date, s) for s in [0, .000001, .5, 43200, 86400]]
    if y > 1960:
        dat = lambda d, f: erfa.dat(*d.timetuple()[:3], f)
        step = dat(date, 0) - dat(prior, 1)
        points.extend((prior, s) for s in [0, 43200, 86399.5, 86399.999999 + min(step, 0)])
        if step > 1e-6:
            points.append((prior, 86400 + step/2))
    for d, s in points:
        if s == 86400:
            d, s = d + dt.timedelta(days=1), 0
        h, rem = divmod(min(int(s), 86399), 3600)
        minute = rem // 60
        utc = erfa.dtf2d("UTC", *d.timetuple()[:3], h, minute, s-h*3600-minute*60)
        tai = erfa.utctai(*utc)
        inverse = erfa.taiutc(*tai)
        # At exact midnight following a fractional insertion the iterative
        # inverse can land on yesterday's branch (up to 1.53 ns in this set).
        limit = 2e-9 if s == 0 and y > 1960 and step > 1e-6 else 1e-10
        assert abs(((inverse[0]-utc[0])+(inverse[1]-utc[1]))*86400) < limit
        offset = erfa.dat(*d.timetuple()[:3], min(1, s/86400))
        history.append([d.isoformat(), float(s), float(tai[1]*86400), float(offset)])
Path("test/fixtures/utc_reference.json").write_text(
    json.dumps(history, separators=(",", ":")).replace("],[", "],\n[") + "\n")
