"""Extract coefficient rows from a local ERFA v2.0.1 checkout (pass its src directory)."""
import hashlib
from pathlib import Path
import re
import sys

destination = Path(__file__).resolve().parents[1] / "priv/earth_orientation"
sources = {
    "nut00a": ("a1538ec0277745db974ab76ca4b678a7602249bccecf9474e2b0268f9c2032ef",
               [("xls", 678, 11), ("xpl", 687, 17)]),
    "s06": ("6ad19dd59c3150d9f065b3f76d254c1cf3adb0cb6bacd6422c1dc6b6f14122ea",
            [(f"s{i}", count, 10) for i, count in enumerate([33, 3, 25, 4, 1])])
}
for source, (digest, tables) in sources.items():
    raw = (Path(sys.argv[1]) / (source + ".c")).read_bytes()
    if hashlib.sha256(raw).hexdigest() != digest:
        raise ValueError(f"unexpected {source} source revision")
    code = re.sub(r"/\*.*?\*/", "", raw.decode(), flags=re.S)
    for name, count, width in tables:
        body = code.split(name + "[] = {", 1)[1].split("};", 1)[0]
        values = re.findall(r"[-+]?\d+(?:\.\d*)?(?:e[-+]?\d+)?", body)
        if len(values) != count * width:
            raise ValueError(f"unexpected {name} dimensions")
        rows = [" ".join(values[i:i+width]) for i in range(0, len(values), width)]
        (destination / (name + ".txt")).write_text("\n".join(rows) + "\n")
