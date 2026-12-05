#!/usr/bin/env python3 -I
"""Generate refactor/renames/<pkg>.exs from the modules a package's lib/ defines.
Usage: renames.py <pkg_dir_name> <Namespace>   e.g. orbital_foundation Orbital.Foundation"""
import re, sys, pathlib
pkg, ns = sys.argv[1], sys.argv[2]
mods = set()
for f in pathlib.Path(f"packages/{pkg}/lib/orbital_dynamics").rglob("*.ex"):
    for m in re.finditer(r"^\s*defmodule (OrbitalDynamics\.[\w.]+) do", f.read_text(), re.M):
        mods.add(m.group(1))
rows = sorted((m, ns + m[len("OrbitalDynamics"):]) for m in mods)
out = "[\n" + ",\n".join(f'  {{"{a}", "{b}"}}' for a, b in rows) + "\n]\n"
pathlib.Path(f"refactor/renames/{pkg}.exs").write_text(out)
