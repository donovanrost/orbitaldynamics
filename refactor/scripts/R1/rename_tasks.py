#!/usr/bin/env python3 -I
"""R1: rename mix tasks defined in the R1 packages from orbital_dynamics.<x> to orbital.<x>
(manifest.lint -> study.lint): git mv task/test files, rewrite every textual reference.
Usage: python3 -I refactor/scripts/R1/rename_tasks.py [--dry-run]"""
import os, re, subprocess, sys, glob
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
PKGS = """orbital_artifact orbital_foundation orbital_astro orbital_events orbital_propagators_nx
orbital_orbit_data orbital_optimization orbital_assurance orbital_mission_analysis orbital_reflector
orbital_mission_reference orbital_mission_verification orbital_bench orbital_studies""".split()
SPECIAL = {"manifest.lint": "study.lint"}
dry = "--dry-run" in sys.argv
tasks = {}
for p in PKGS:
    for f in glob.glob(f"{ROOT}/packages/{p}/lib/mix/tasks/orbital_dynamics.*.ex"):
        name = os.path.basename(f)[len("orbital_dynamics."):-3]
        tasks["orbital_dynamics." + name] = "orbital." + SPECIAL.get(name, name)
print("TASKS", *sorted(f"{a} -> {b}" for a, b in tasks.items()), sep="\n  ")
if dry: sys.exit(0)
# 1. move files
for p in PKGS:
    for f in glob.glob(f"{ROOT}/packages/{p}/*/mix/tasks/orbital_dynamics.*"):
        base = os.path.basename(f)[len("orbital_dynamics."):]
        stem = re.sub(r"(_test)?\.exs?$", "", base)
        new = "orbital." + SPECIAL.get(stem, stem) + base[len(stem):]
        subprocess.run(["git", "mv", f, os.path.join(os.path.dirname(f), new)], check=True, cwd=ROOT)
# 2. rewrite references
pat = re.compile(r"(?<![\w.])(" + "|".join(re.escape(t) for t in sorted(tasks, key=len, reverse=True)) + r")(?![\w])")
skip = {".git", "_build", "deps", "node_modules", ".oracle", "cover"}
skip_files = ("refactor/nodes/", "refactor/DECISIONS.md", "refactor/BUGS.md", "refactor/oracle_expected.md",
              "refactor/DAG.md", "refactor/scripts/", "refactor/renames/")
n = 0
for dp, dns, fns in os.walk(ROOT):
    dns[:] = [d for d in dns if d not in skip]
    for fn in fns:
        path = os.path.join(dp, fn)
        rel = os.path.relpath(path, ROOT)
        if rel.startswith(skip_files) or not fn.endswith((".ex", ".exs", ".md", ".sh", ".json", ".yml", ".yaml", ".txt", ".toml")) and fn not in ("gate", "oracle"):
            continue
        try: s = open(path).read()
        except Exception: continue
        t = pat.sub(lambda m: tasks[m.group(1)], s)
        if t != s:
            open(path, "w").write(t); n += 1; print("rewrote", rel)
print("files rewritten:", n)
