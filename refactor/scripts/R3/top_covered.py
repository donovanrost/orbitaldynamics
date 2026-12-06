#!/usr/bin/env python3 -I
"""R3: modules defined in packages/orbital_dynamics (lib+test) that a rename map (exact or prefix) would rename.
These must be protected by identity entries in keep.exs (or be intentionally renamed)."""
import re, glob, os
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
m = {}
for f in glob.glob(f"{ROOT}/refactor/renames/*.exs"):
    for a, b in re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', open(f).read()): m[a] = b
for f in sorted(glob.glob(f"{ROOT}/packages/orbital_dynamics/**/*.ex*", recursive=True)):
    if "/deps/" in f or "/_build/" in f: continue
    for mod in re.findall(r"^\s*defmodule\s+([A-Z][\w.]*)\s+do", open(f).read(), re.M):
        parts = mod.split(".")
        for i in range(len(parts), 0, -1):
            k = ".".join(parts[:i])
            if k in m:
                if m[k] != k: print(mod, "=>", k, "->", m[k], os.path.relpath(f, ROOT))
                break
