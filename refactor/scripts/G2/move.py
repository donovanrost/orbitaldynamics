#!/usr/bin/env python3 -I
"""G2: git mv every lib/test file the G1 move map assigns to orbital_campaign_evidence, write the rename map.

Run from the workspace root after `mix orbital.new_package orbital_campaign_evidence ...` (see
refactor/nodes/G2.md). Files keep their module names and relative paths; the rename is R3's job.
"""
import os, re, subprocess
SRC = "packages/orbital_dynamics"
DST = "packages/orbital_campaign_evidence"
T = "campaign_evidence"
m = open("refactor/analysis/campaign_move_map.exs").read()
libs = sorted(f for f, t in re.findall(r'^    "([^"]+\.exs?)" => :(\w+),?$', m, re.M) if t == T)
tests = sorted(f for f, a, b in re.findall(r'^    "([^"]+)" => \{:(\w+), :(\w+)\}', m, re.M) if a == T)
def mv(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    subprocess.check_call(["git", "mv", src, dst])
for f in libs: mv(f"{SRC}/lib/{f}", f"{DST}/lib/{f}")
for f in tests: mv(f"{SRC}/test/{f}", f"{DST}/test/{f}")
print(len(libs), "lib files,", len(tests), "tests moved")
# rename map: Old => New for every module (lib) and test module
sec = lambda name: re.search(rf'^    {name}: \[\n(.*?)^    \],?$', m[m.index(f"  {name}: %{{") if False else 0:], re.M | re.S)
def pairs(top, key):
    start = m.index(f"  {top}: %{{")
    body = m[start:]
    i = body.index(f"    {key}: [")
    j = body.index("\n    ]", i)
    return re.findall(r'\{"([\w.]+)", "([\w.]+)"\}', body[i:j])
ren = pairs("renames", T) + pairs("test_renames", T)
os.makedirs("refactor/renames", exist_ok=True)
with open("refactor/renames/orbital_campaign_evidence.exs", "w") as fh:
    fh.write("# Recorded by G2 from refactor/analysis/campaign_move_map.exs; applied by the rename barrier (R3).\n# Every module (lib and test) moved into orbital_campaign_evidence is listed explicitly.\n[\n")
    fh.write(",\n".join(f'  {{"{a}", "{b}"}}' for a, b in ren))
    fh.write("\n]\n")
print(len(ren), "renames")
