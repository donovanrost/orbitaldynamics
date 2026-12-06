#!/usr/bin/env python3 -I
"""F8 step 2c (run once, after bump_versions.py): fix references to renamed fixture files
(`name_vN.json`, `name.vN.json`, `name.vN.artifacts.json`) and Elixir literals that pair a bumped
`schema_contract` with its old `schema_version`.  Usage: bump_path_refs.py LIST_FILE
"""
import os, re, subprocess, sys
ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
names = {}
for line in open(sys.argv[1]).read().split():
    m = re.match(r"(.+)\.v(\d+)\.schema\.json$", line)
    if m: names[m.group(1)] = int(m.group(2))
alt = "|".join(sorted(map(re.escape, names), key=len, reverse=True))
ref = re.compile(r"(?<![A-Za-z0-9_])(" + alt + r")([._])v(\d+)(?=(?:\.artifacts)?\.json)")
def fref(m):
    return f"{m.group(1)}{m.group(2)}v{int(m.group(3))+1}" if names[m.group(1)] == int(m.group(3)) else m.group(0)
# `"schema_contract" => "name.v(N+1)", "schema_version" => N`
lit = re.compile(r'("schema_contract"\s*=>\s*"(' + alt + r')\.v(\d+)",\s*"schema_version"\s*=>\s*)(\d+)')
def flit(m):
    return m.group(1) + str(int(m.group(3))) if names[m.group(2)] + 1 == int(m.group(3)) and int(m.group(4)) == int(m.group(3)) - 1 else m.group(0)
lit2 = re.compile(r'("schema_version"\s*=>\s*)(\d+)(,\s*"schema_contract"\s*=>\s*"(' + alt + r')\.v(\d+)")')
def flit2(m):
    return m.group(1) + str(int(m.group(5))) + m.group(3) if names[m.group(4)] + 1 == int(m.group(5)) and int(m.group(2)) == int(m.group(5)) - 1 else m.group(0)
n = 0
for d, dirs, fs in os.walk(os.path.join(ROOT, "packages")):
    dirs[:] = [x for x in dirs if x not in {"_build", "deps", "node_modules", "schemas"}]
    for f in fs:
        if os.path.splitext(f)[1] not in {".ex", ".exs", ".md", ".json"}: continue
        p = os.path.join(d, f)
        t = open(p, encoding="utf-8").read()
        u = ref.sub(fref, t)
        if f.endswith((".ex", ".exs")):
            u = lit2.sub(flit2, lit.sub(flit, u))
        if u != t:
            open(p, "w", encoding="utf-8").write(u); n += 1
print("files", n)
