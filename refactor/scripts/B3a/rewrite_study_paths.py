#!/usr/bin/env python3
"""B3a: studies/ moved to packages/orbital_mission_analysis/priv/studies.

lib/   : "studies/X"  ->  Application.app_dir(:orbital_mission_analysis, "priv/studies/X")
tests, dev scripts, markdown docs: relative studies/ -> priv/studies/ (cwd is the package dir).
Run from the repository root after the git mv step (see refactor/nodes/B3a.md).
"""
import re, pathlib

ROOT = pathlib.Path("packages/orbital_mission_analysis")

def sub(path, fn):
    s = path.read_text()
    t = fn(s)
    if t != s:
        path.write_text(t)

lib_re = re.compile(r'"studies/([A-Za-z0-9_#{}.]+)"')
for p in (ROOT / "lib").rglob("*.ex"):
    sub(p, lambda s: lib_re.sub(r'Application.app_dir(:orbital_mission_analysis, "priv/studies/\1")', s))

rel_re = re.compile(r'"studies/')
for d in ("test", "dev"):
    for p in list((ROOT / d).rglob("*.ex")) + list((ROOT / d).rglob("*.exs")):
        sub(p, lambda s: rel_re.sub('"priv/studies/', s))

sub(ROOT / "priv/validation/mission_analysis_orekit/export_inputs.exs",
    lambda s: rel_re.sub('"priv/studies/', s))

md_re = re.compile(r'(?<![\w/.])studies/')
for p in (ROOT / "docs").rglob("*.md"):
    sub(p, lambda s: md_re.sub('priv/studies/', s))
for p in (ROOT / "priv/validation").rglob("*.md"):
    sub(p, lambda s: md_re.sub('priv/studies/', s))
