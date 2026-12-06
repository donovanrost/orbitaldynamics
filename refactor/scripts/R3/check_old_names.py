#!/usr/bin/env python3 -I
"""R3 check: no old module names of renamed modules remain in packages/*/{lib,test,mix.exs,layers.exs,README.md}
and tools/. Uses every old name in refactor/renames/*.exs except keep.exs (identity entries).
Allowed leftovers (reported separately as 'strings'): occurrences inside string literals in lib/test that are
artifact/evidence prose (see refactor/nodes/R3.md). Exit 1 if any code-position reference remains.
Usage: python3 -I refactor/scripts/R3/check_old_names.py [--strings]"""
import os, re, sys, glob
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
olds = set()
keep = set()
R3 = {"orbital_" + p for p in "bench cadence campaign campaign_evidence evidence replanning review studies".split()}
for f in glob.glob(f"{ROOT}/refactor/renames/*.exs") + [f"{ROOT}/refactor/scripts/R3/keep.exs"]:
    if os.path.basename(f)[:-4] not in R3 | {"keep"}: continue
    for a, b in re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', open(f).read()):
        (keep if f.endswith("keep.exs") else olds).add(a)
olds = {o for o in olds if o not in keep}
pat = re.compile(r"(?<![\w.])(" + "|".join(re.escape(o) for o in sorted(olds, key=len, reverse=True)) + r")(?![\w])")
def in_string(line, pos):
    return line[:pos].count('"') % 2 == 1
code, strings = [], []
files = []
for p in glob.glob(f"{ROOT}/packages/*"):
    for sub in ("lib", "test"):
        files += glob.glob(f"{p}/{sub}/**/*.ex*", recursive=True)
    files += glob.glob(f"{p}/mix.exs") + glob.glob(f"{p}/layers.exs") + glob.glob(f"{p}/README.md")
files += glob.glob(f"{ROOT}/apps/*/lib/**/*.ex*", recursive=True) + glob.glob(f"{ROOT}/apps/*/test/**/*.ex*", recursive=True)
files += glob.glob(f"{ROOT}/tools/orbital_oracle/lib/**/*.ex*", recursive=True)
for f in files:
    if "/deps/" in f or "/_build/" in f: continue
    for i, line in enumerate(open(f), 1):
        for m in pat.finditer(line):
            full = re.match(r"[\w.]+", line[m.start():]).group(0)
            if any(full == k or full.startswith(k + ".") for k in keep): continue
            (strings if in_string(line, m.start()) or line.lstrip().startswith("#") else code).append(
                f"{os.path.relpath(f, ROOT)}:{i}: {m.group(1)}")
for c in code: print("CODE", c)
if "--strings" in sys.argv:
    for c in strings: print("STR ", c)
print(f"code references: {len(code)}; string/comment references: {len(strings)}")
sys.exit(1 if code else 0)
