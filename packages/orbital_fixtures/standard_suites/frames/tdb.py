"""Write geocentric ERFA dtdb values at the five retained TT epochs."""
import json
from pathlib import Path
import erfa

assert erfa.__version__ == "2.0.1.5" and erfa.version.erfa_version == "2.0.1"
epochs = [-883656000, -129600, 844344000, 729604800, 3187166400]
rows = [[s, float(erfa.dtdb(2451545, s / 86400, 0, 0, 0, 0))] for s in epochs]
Path(__file__).with_name("tdb.json").write_text(json.dumps(rows, indent=2) + "\n")
