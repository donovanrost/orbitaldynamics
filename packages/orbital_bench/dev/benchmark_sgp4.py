"""Single-core python-sgp4 comparator for benchmark_sgp4.exs (30,000 objects, 200 per tile)."""
import time
from pathlib import Path
import numpy as np
from sgp4.api import Satrec,SatrecArray,WGS72
from importlib.metadata import version
assert version("sgp4") == "2.25"
text=(Path(__file__).resolve().parents[2]/"orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE").read_text()
lines=[s for s in text.splitlines() if s.startswith(("1 ","2 "))]
shapes=[Satrec.twoline2rv(lines[2*i][:69],lines[2*i+1][:69]) for i in [0]*7+[1,3,24]]
catalog=[]
whole=2451545.+200000000//86400
fraction=(200000000%86400)/86400
for idx in range(30000):
    ref=shapes[idx%10]
    sat=Satrec()
    sat.sgp4init(WGS72,'i',idx,whole+fraction-2433281.5,ref.bstar,ref.ndot,ref.nddot,ref.ecco,ref.argpo,ref.inclo,ref.mo,ref.no_kozai,ref.nodeo)
    catalog.append(sat)
tiles=[SatrecArray(catalog[i:i+200]) for i in range(0,30000,200)]
jd=np.full(1440,whole)
fr=fraction+np.arange(1440)/1440.
start=time.perf_counter()
for tile in tiles:
    error,r,v=tile.sgp4(jd,fr)
    assert not error.any()
elapsed=time.perf_counter()-start
print(f"{elapsed:.6f} s, {30000*1440/elapsed:.0f} states/s")
