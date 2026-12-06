#!/usr/bin/env python3 -I
"""F8 step 2d: Elixir literals of artifacts that carry no schema_contract (campaign plan/repair/strategy,
candidate_refresh): `"schema_version" => N` adjacent to the signature key gets the new version."""
import os, re, subprocess
ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
PL = {"1": 2, "2": 3, "3": 4}
a = re.compile(r'("schema_version"\s*=>\s*)([123])(,\s*"planner"\s*=>\s*"campaign_planner\.v)([123])"')
b = re.compile(r'("planner"\s*=>\s*"campaign_planner\.v)([123])("\s*,\s*"schema_version"\s*=>\s*)([123])')
c = re.compile(r'("schema_version"\s*=>\s*)1(,\s*"artifact_type"\s*=>\s*"candidate_refresh")')
d_ = re.compile(r'("artifact_type"\s*=>\s*"candidate_refresh"\s*,\s*"schema_version"\s*=>\s*)1')
def fa(m): return m.group(1) + str(PL[m.group(4)]) + m.group(3) + m.group(4) + '"' if m.group(2) == m.group(4) else m.group(0)
def fb(m): return m.group(1) + m.group(2) + m.group(3) + str(PL[m.group(2)]) if m.group(2) == m.group(4) else m.group(0)
n = 0
for dd, dirs, fs in os.walk(os.path.join(ROOT, "packages")):
    dirs[:] = [x for x in dirs if x not in {"_build", "deps", "node_modules"}]
    for f in fs:
        if not f.endswith((".ex", ".exs")): continue
        p = os.path.join(dd, f); t = open(p, encoding="utf-8").read()
        u = d_.sub(r"\g<1>2", c.sub(r"\g<1>2\2", b.sub(fb, a.sub(fa, t))))
        if u != t: open(p, "w", encoding="utf-8").write(u); n += 1
print("files", n)
