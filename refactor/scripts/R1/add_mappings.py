#!/usr/bin/env python3 -I
"""Add mappings for every uncovered module (see uncovered.py) to refactor/renames/<pkg>.exs, keep sorted,
plus `refactor/renames/_keep.exs`-style identity entries are NOT added here (see keep.exs).
Rule: OrbitalDynamics.X -> Orbital.<Ns>.X ; Mix.Tasks.OrbitalDynamics.X -> Mix.Tasks.Orbital.X.
Usage: python3 -I refactor/scripts/R1/add_mappings.py   (then run `mix format` on the maps)"""
import re, os, subprocess, glob
here = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(here, "..", "..", ".."))
out = subprocess.run(["python3", "-I", os.path.join(here, "uncovered.py")], capture_output=True, text=True).stdout
def ns(pkg): return "".join(w.capitalize() for w in pkg.removeprefix("orbital_").split("_"))
new = {}
for line in out.splitlines():
    pkg, mod, _ = line.split(" ", 2)
    if mod.startswith("Mix.Tasks.OrbitalDynamics."):
        tgt = "Mix.Tasks.Orbital." + mod.removeprefix("Mix.Tasks.OrbitalDynamics.")
    else:
        tgt = f"Orbital.{ns(pkg)}." + mod.removeprefix("OrbitalDynamics.")
    new.setdefault(pkg, []).append((mod, tgt))
for pkg, adds in new.items():
    f = f"{ROOT}/refactor/renames/{pkg}.exs"
    txt = open(f).read()
    head = txt[:txt.index("[")]
    entries = re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', txt)
    entries = sorted(set(entries + adds))
    body = "[\n" + ",\n".join(f'  {{"{a}", "{b}"}}' for a, b in entries) + "\n]\n"
    open(f, "w").write(head + body)
    print(pkg, len(adds))
