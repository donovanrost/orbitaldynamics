"""Regenerate with uv run --no-project --with pyerfa==2.0.1.5 dev/epoch_reference.py."""
from datetime import datetime, timedelta
from fractions import Fraction
import json
from math import sin
from pathlib import Path
import re

import erfa

root = Path(__file__).resolve().parents[1]
origin = datetime(2000, 1, 1, 12)
unit = 10**15
vectors = []
cases = [(datetime(year, 6, 1, 1, 23, 45), 123456789012345)
         for year in [1900, 1972, 2000, 2026, 2100]]
for boundary in [datetime(1900, 3, 1), datetime(2000, 1, 1), origin,
                 datetime(2000, 2, 29), datetime(2100, 1, 1), datetime(2100, 3, 1)]:
    cases.extend([(boundary - timedelta(seconds=1), unit - 1), (boundary, 0), (boundary, 1)])
for date, fs in cases:
    whole = int((date - origin).total_seconds())
    seconds = Fraction(whole) + Fraction(fs, unit)
    day = sum(erfa.cal2jd(date.year, date.month, date.day))
    fraction = float((seconds + 43200) % 86400 / 86400)
    offsets = {}
    for name in ["taitt", "tttcg", "tcgtt", "tdbtcb", "tcbtdb"]:
        d, f = getattr(erfa, name)(day, fraction)
        offsets[name] = float(((d - day) + (f - fraction)) * 86400)
    t = float(seconds / 3155760000)
    # USNO Circular 179, equation 2.6, amplitudes in microseconds.
    offsets["tttdb"] = sum(a*sin(b*t+c) for a,b,c in [
        (1657,628.3076,6.2401), (22,575.3385,4.2970), (14,1256.6152,6.1969),
        (5,606.9777,4.0212), (5,52.9691,0.4444), (2,21.3299,5.5431),
        (10*t,628.3076,4.2490)]) / 1e6
    delta = Fraction(-2*unit-987654321098765, unit)
    digits = f"{fs:015}" if fs else "000000"
    vectors.append(dict(text=f"{date.isoformat()}.{digits}", seconds=whole, fs=fs,
                        shifted=divmod(int((seconds+delta)*unit), unit), offsets=offsets))

leaps = []
data = (root / "priv/Leap_Second.dat").read_text()
for day, month, year, offset in re.findall(r"^\s*\d+\.0\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)", data, re.M):
    if int(offset) == 10:
        continue
    midnight = datetime(int(year), int(month), int(day))
    for ms in [-1, 1]:
        utc = midnight + timedelta(milliseconds=ms)
        d, f = erfa.dtf2d("UTC", *utc.timetuple()[:5], utc.second + utc.microsecond/1e6)
        td, tf = erfa.utctai(d,f)
        leaps.append([int((midnight-origin).total_seconds()), ms, int(offset),
                      float(((td - sum(erfa.cal2jd(*midnight.timetuple()[:3]))) + tf)*86400)])
(root / "test/fixtures/epoch_reference.json").write_text(
    json.dumps(dict(vectors=vectors, leaps=leaps), indent=2) + "\n")
