#!/usr/bin/env python3 -I
"""F8 step 2: bump the contract version of every artifact whose exported schema changed.

Input: a file listing the changed schema files (`name.vN.schema.json`, one per line).
Rewrites `name.vN` -> `name.v(N+1)` across packages/ (code, tests, docs, fixtures), renames
`name_vN.json` / `name.vN.json` fixture files, and bumps `version: N` in the spec headers.
Usage: bump_versions.py LIST_FILE
"""
import os, re, subprocess, sys

ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
names = {}
for line in open(sys.argv[1]).read().split():
    m = re.match(r"(.+)\.v(\d+)\.schema\.json$", line)
    if m:
        names[m.group(1)] = int(m.group(2))
EXT = {".ex", ".exs", ".json", ".md", ".txt"}
SKIP = {"_build", "deps", "node_modules", ".git"}
alt = "|".join(sorted(map(re.escape, names), key=len, reverse=True))
pat = re.compile(r"(?<![A-Za-z0-9_])(" + alt + r")\.v(\d+)(?![0-9])")
fpat = re.compile(r"(?<![A-Za-z0-9])(" + alt + r")([._])v(\d+)(?=\.(?:schema\.)?json$)")

def bump(m):
    n, v = m.group(1), int(m.group(2))
    return f"{n}.v{v + 1}" if names[n] == v else m.group(0)

spec_pat = re.compile(r'(contract: "(%s)\.v(\d+)",\s*family: "[a-z_0-9]+",\s*version: )(\d+)' % alt)
def spec_bump(m):
    return m.group(1) + str(int(m.group(3)))  # contract already bumped; version = new N

changed = moved = 0
for top in ("packages",):
    for d, dirs, files in os.walk(os.path.join(ROOT, top)):
        dirs[:] = [x for x in dirs if x not in SKIP]
        for f in files:
            if os.path.splitext(f)[1] not in EXT:
                continue
            full = os.path.join(d, f)
            rel = os.path.relpath(full, ROOT)
            if "/schemas/" in rel and f.endswith(".schema.json") or f == "orbital_dynamics.schema_bundle.v1.json":
                continue  # regenerated
            try:
                t = open(full, encoding="utf-8").read()
            except Exception:
                continue
            n = pat.sub(bump, t)
            n = spec_pat.sub(spec_bump, n)
            if n != t:
                open(full, "w", encoding="utf-8").write(n); changed += 1
            m = fpat.match(f) if False else None
            fm = re.match(r"^(" + alt + r")([._])v(\d+)(\.(?:schema\.|artifacts\.)?json)$", f)
            if fm and "/studies/" not in rel and names[fm.group(1)] == int(fm.group(3)):
                nf = f"{fm.group(1)}{fm.group(2)}v{int(fm.group(3)) + 1}{fm.group(4)}"
                subprocess.check_call(["git", "mv", rel, os.path.join(os.path.dirname(rel), nf)], cwd=ROOT)
                moved += 1
print("changed", changed, "moved", moved)
