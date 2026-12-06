#!/usr/bin/env python3 -I
"""R3: per rename map, count entries whose old module is still defined (defmodule OLD do) somewhere in packages/.
Usage: python3 -I refactor/scripts/R3/unapplied.py [-v]"""
import re, glob, os, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
defs = {}
for f in glob.glob(f"{ROOT}/packages/*/lib/**/*.ex", recursive=True) + glob.glob(f"{ROOT}/packages/*/test/**/*.exs", recursive=True):
    if "/deps/" in f or "/_build/" in f: continue
    for m in re.findall(r"^\s*defmodule\s+([A-Z][\w.]*)\s+do", open(f).read(), re.M):
        defs.setdefault(m, []).append(os.path.relpath(f, ROOT))
for f in sorted(glob.glob(f"{ROOT}/refactor/renames/*.exs")):
    ents = re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', open(f).read())
    un = [(a, b) for a, b in ents if a in defs and a != b]
    print(os.path.basename(f), f"{len(un)}/{len(ents)} unapplied")
    if "-v" in sys.argv:
        for a, b in un: print("   ", a, "->", b, defs[a][0].split("/")[1])
