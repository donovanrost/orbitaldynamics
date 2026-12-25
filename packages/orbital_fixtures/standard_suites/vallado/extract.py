"""Restore the published Vallado verification files byte-for-byte from python-sgp4."""
import hashlib
import json
from importlib.metadata import version
from importlib.resources import files
from pathlib import Path

root = Path(__file__).resolve().parent
if version("sgp4") != "2.25":
    raise ValueError("the reference distribution must be sgp4 2.25")
pins = {m["name"]: m["sha256"] for m in json.loads((root / "dataset.json").read_bytes())["members"]}
for name in ("SGP4-VER.TLE", "tcppver.out"):
    data = files("sgp4").joinpath(name).read_bytes()
    if hashlib.sha256(data).hexdigest() != pins[name]:
        raise ValueError(f"upstream SHA-256 mismatch for {name}")
    (root / name).write_bytes(data)
