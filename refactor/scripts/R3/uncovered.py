#!/usr/bin/env python3 -I
"""List modules defined in the R3 packages' lib/ and test/ that no rename map covers.

Usage: python3 -I refactor/scripts/R2/uncovered.py [--all-tests]
A module is covered when a map entry equals it or is a whole-segment prefix of it.
Prints `package module file` for each uncovered module (exit 1 if any).
"""
import re, glob, os, sys, ast

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PKGS = """orbital_bench orbital_cadence orbital_campaign orbital_campaign_evidence orbital_replanning orbital_review orbital_studies orbital_evidence""".split()

def load_map():
    m = {}
    for f in glob.glob(f"{ROOT}/refactor/renames/*.exs"):
        txt = open(f).read()
        for a, b in re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', txt):
            m[a] = b
    return m

def covered(mod, m):
    parts = mod.split(".")
    return any(".".join(parts[:i]) in m for i in range(len(parts), 0, -1))

def main():
    m = load_map()
    bad = 0
    for p in PKGS:
        for f in sorted(glob.glob(f"{ROOT}/packages/{p}/**/*.ex*", recursive=True)):
            rel = os.path.relpath(f, f"{ROOT}/packages/{p}")
            if rel.split(os.sep)[0] not in ("lib", "test") or "/deps/" in f or "/_build/" in f:
                continue
            for mod in re.findall(r'^\s*defmodule\s+([A-Z][\w.]*)\s+do', open(f).read(), re.M):
                # relative (nested) names are covered through their parent module
                if not mod.startswith(("OrbitalDynamics", "Mix.Tasks.OrbitalDynamics")):
                    continue
                if not covered(mod, m):
                    bad += 1
                    print(p, mod, rel)
    sys.exit(1 if bad else 0)

main()
