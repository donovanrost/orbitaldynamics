"""Generate the offline parity fixture, or the complete four-configuration grid (--full PATH)."""
import argparse
import hashlib
import json
from importlib.metadata import version
from pathlib import Path
from sgp4.model import Satrec as PythonSatrec
from sgp4.api import Satrec, WGS72, WGS72OLD, WGS84, accelerated

package = Path(__file__).resolve().parents[1]
source = package.parent / "orbital_orbit_data/test/fixtures/tle/SGP4-VER.TLE"
assert accelerated and version("sgp4") == "2.25"
assert hashlib.sha256(source.read_bytes()).hexdigest() == "d246d1d9d768ace445a38a965713fa9ba52d80fd8a41a0502ff83d7acffe2881"
parser = argparse.ArgumentParser(__doc__)
parser.add_argument("--full", type=Path)
options = parser.parse_args()

def offsets(suffix):
    start, stop, step = map(float, suffix.split())
    yield 0.0
    current = start
    while current <= stop:
        if current != 0 or start != 0:
            yield current
        current += step
    if current-stop < step-1e-6:
        yield stop

lines = [line for line in source.read_text().splitlines() if line.startswith(("1 ", "2 "))]
cases = []
for idx,(first,second) in enumerate(zip(lines[::2],lines[1::2])):
    ref = Satrec.twoline2rv(first[:69],second[:69])
    days = ref.jdsatepoch + ref.jdsatepochF - 2433281.5
    for gravity,code,mode in [('wgs72',WGS72,'i'),('wgs72',WGS72,'a'),('wgs72old',WGS72OLD,'i'),('wgs84',WGS84,'i')]:
        sat = Satrec()
        sat.sgp4init(code,mode,ref.satnum,days,ref.bstar,ref.ndot,ref.nddot,ref.ecco,ref.argpo,ref.inclo,ref.mo,ref.no_kozai,ref.nodeo)
        rows = []
        distinguish = False
        for t in offsets(second[69:]):
            err,r,v = sat.sgp4_tsince(t)
            rows.append([t,err] if err else [t,0,*r,*v])
            if err:
                break
            base_error, base_r, _ = ref.sgp4_tsince(t)
            distinguish |= bool(base_error) or max(abs(a-b) for a,b in zip(r,base_r)) > 1e-9
        if options.full or (gravity == 'wgs72' and (mode == 'i' or distinguish)) or (gravity != 'wgs72' and ref.satnum in (5,4632,8195)):
            intermediates = {}
            if idx in (0,1,3,24) and gravity == "wgs72" and mode == "i":
                diagnostic = PythonSatrec.twoline2rv(first[:69],second[:69])
                intermediates = dict(no_unkozai=diagnostic.no_unkozai,irez=diagnostic.irez,isimp=diagnostic.isimp)
            cases.append(dict(**intermediates,index=idx,gravity=gravity,mode='improved' if mode=='i' else 'afspc',
                              epoch_days=days,gsto=sat.gsto,method=sat.method,rows=rows))
target = options.full or package/"test/fixtures/parity.json"
target.write_text(json.dumps(cases,separators=(',',':'),allow_nan=False)+'\n')
