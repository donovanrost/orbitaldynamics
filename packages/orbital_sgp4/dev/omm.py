"""Compare the unified initialization convention with python-sgp4's OMM initializer."""
from pathlib import Path
import json
from sgp4 import omm
from sgp4.api import Satrec
from importlib.metadata import version
assert version("sgp4") == "2.25"
fixtures=Path(__file__).resolve().parents[1]/"test/fixtures"
fields=dict(map(str.strip,line.split("=",1)) for line in (fixtures/"deep_space.kvn").read_text().splitlines() if line)
model=Satrec()
omm.initialize(model,fields)
rows=[]
for t in (0.,1440.,14400.):
    error,r,v=model.sgp4_tsince(t)
    assert not error
    rows.append([t,*r,*v])
(fixtures/"omm.json").write_text(json.dumps(rows,indent=2)+"\n")
