#!/usr/bin/env python3 -I
"""List modules defined OUTSIDE the R1 packages (planning, dynamics, workbench, tools) that a rename map
would rename. Those are renamed unintentionally by the tool and must be reviewed.
Usage: python3 -I refactor/scripts/R1/leaks.py"""
import re, glob, os, importlib.util
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("unc", os.path.join(here, "uncovered.py"))
src = open(os.path.join(here, "uncovered.py")).read().replace("\nmain()\n", "\n")
ns = {"__file__": os.path.join(here, "uncovered.py")}
exec(compile(src, "uncovered", "exec"), ns)
m = ns["load_map"](); ROOT = ns["ROOT"]; PKGS = set(ns["PKGS"])
for f in sorted(glob.glob(f"{ROOT}/packages/*/**/*.ex*", recursive=True) + glob.glob(f"{ROOT}/apps/**/*.ex*", recursive=True)):
    if "/deps/" in f or "/_build/" in f: continue
    parts = os.path.relpath(f, ROOT).split(os.sep)
    if parts[0] == "packages" and parts[1] in PKGS: continue
    for mod in re.findall(r'^\s*defmodule\s+([A-Z][\w.]*)\s+do', open(f).read(), re.M):
        if ns["covered"](mod, m): print(mod, os.path.relpath(f, ROOT))
