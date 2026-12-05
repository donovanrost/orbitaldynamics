#!/usr/bin/env python3 -I
"""C4 helper: read `mix compile` output on stdin and delete the `unused import M.f/a` entries
(and unused local `defp f/a` the compiler reports) it names from the files' `only:` lists.

    (cd packages/orbital_dynamics && mix compile 2>&1) | python3 -I prune_imports.py packages/orbital_dynamics
"""
import re, sys, os
root = sys.argv[1]
out = sys.stdin.read()
pat = re.compile(r"warning: unused import ([\w.]+)\.(\w+)/(\d+)\n(?:.*\n)*?\s*└─ ([\w/._]+):(\d+)")
seen = {}
for m in pat.finditer(out):
    seen.setdefault(m.group(4), set()).add((m.group(2), m.group(3)))
for f, entries in seen.items():
    p = os.path.join(root, f)
    s = open(p).read()
    for name, arity in entries:
        s2 = re.sub(r"\n\s*%s: %s,?(?=\n)" % (re.escape(name), arity), "", s, count=1)
        if s2 == s:
            s2 = re.sub(r"%s: %s,\s*" % (re.escape(name), arity), "", s, count=1)
        if s2 == s:
            s2 = re.sub(r",\s*%s: %s" % (re.escape(name), arity), "", s, count=1)
        s = s2
    open(p, "w").write(s)
    print("pruned", f, sorted(entries))
