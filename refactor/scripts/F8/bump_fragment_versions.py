#!/usr/bin/env python3 -I
"""F8 step 2e: fragment specs that declare `field :schema_contract ... const: "x.vN"` followed by
`field :schema_version ... const: K` get K = N when x was bumped (K == N-1)."""
import os, re, subprocess, sys
ROOT = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip()
names = set()
for line in open(sys.argv[1]).read().split():
    m = re.match(r"(.+)\.v(\d+)\.schema\.json$", line)
    if m: names.add(m.group(1))
pat = re.compile(r'(const: "([a-z_0-9]+)\.v(\d+)"\s*field :schema_version[^\n]*\n(?:[^\n]*\n){0,3}?\s*const: )(\d+)')
def f(m):
    return m.group(1) + m.group(3) if m.group(2) in names and int(m.group(4)) == int(m.group(3)) - 1 else m.group(0)
n = 0
for d, dirs, fs in os.walk(os.path.join(ROOT, "packages")):
    dirs[:] = [x for x in dirs if x not in {"_build", "deps"}]
    for fn in fs:
        if fn.endswith(".ex"):
            p = os.path.join(d, fn); t = open(p).read(); u = pat.sub(f, t)
            if u != t: open(p, "w").write(u); n += 1; print(p)
print(n)
