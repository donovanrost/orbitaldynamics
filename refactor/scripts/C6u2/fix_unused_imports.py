#!/usr/bin/env python3
"""Reads `mix compile` output on stdin; removes `unused import Mod.fun/N` entries from the
`only:` lists of the reported files, and reports unused private functions (manual)."""
import re, sys, collections
out = sys.stdin.read()
imports = collections.defaultdict(list)
for m in re.finditer(r"warning: unused import [\w.]+\.(\w+)/(\d+)\n.*?└─ ([^\s:]+):(\d+)", out, re.S):
    imports[m.group(3)].append((m.group(1), m.group(2)))
for f, items in imports.items():
    s = open(f).read()
    for name, ar in set(items):
        s2 = re.sub(r"\n?\s*%s: %s,?" % (name, ar), "", s, count=1)
        if s2 == s:
            s2 = re.sub(r"%s: %s,?\s*" % (name, ar), "", s, count=1)
        s = s2
    s = re.sub(r",(\s*\])", r"\1", s)
    s = re.sub(r"(only:\s*\[)\s*\]", r"only: []", s)
    open(f, "w").write(s)
    print("fixed", f, len(set(items)))
for m in re.finditer(r"warning: function (\w+/\d+) is unused\n.*?└─ ([^\s:]+):(\d+)", out, re.S):
    print("UNUSED FN", m.group(1), m.group(2), m.group(3))

# whole-module unused imports
for m in re.finditer(r"warning: unused import ([\w.]+)\n.*?└─ ([^\s:]+):(\d+)", out, re.S):
    mod, f = m.group(1), m.group(2)
    if re.match(r"[\w.]+\.\w+/\d+$", mod): continue
    s = open(f).read()
    s2 = re.sub(r"\n  import %s(?:,\s*only: (?:\[[^\]]*\]|\[\]))?\n" % re.escape(mod), "\n", s, count=1)
    if s2 != s:
        open(f, "w").write(s2); print("removed import", mod, f)
