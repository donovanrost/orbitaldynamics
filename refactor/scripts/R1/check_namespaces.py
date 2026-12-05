#!/usr/bin/env python3 -I
"""R1 check: every top-level module defined in an R1 package's lib/ and test/ lives under Orbital.<Pkg> (or
Mix.Tasks.Orbital.*). Prints offenders (package, module, file). Exit 1 if any."""
import re, glob, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PKGS = """orbital_artifact orbital_foundation orbital_astro orbital_events orbital_propagators_nx
orbital_orbit_data orbital_optimization orbital_assurance orbital_mission_analysis orbital_reflector
orbital_mission_reference orbital_mission_verification orbital_bench orbital_studies""".split()
bad = 0
for p in PKGS:
    ns = "".join(w.capitalize() for w in p.removeprefix("orbital_").split("_"))
    for f in sorted(glob.glob(f"{ROOT}/packages/{p}/**/*.ex*", recursive=True)):
        rel = os.path.relpath(f, f"{ROOT}/packages/{p}")
        if rel.split(os.sep)[0] not in ("lib", "test") or "/deps/" in f or "/_build/" in f: continue
        for mod in re.findall(r"^defmodule\s+([A-Z][\w.]*)\s+do", open(f).read(), re.M):
            if mod == f"Orbital.{ns}" or mod.startswith(f"Orbital.{ns}.") or mod.startswith("Mix.Tasks.Orbital."): continue
            bad += 1; print(p, mod, rel)
sys.exit(1 if bad else 0)
