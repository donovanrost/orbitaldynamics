#!/usr/bin/env python3
"""List specs whose `semantic_checks/2` still delegates to an old hand-written `*Contracts` /
`*Validation` module (a "bridge", see refactor/nodes/C6u.md). Prints nothing when none remain."""
import re, glob, sys
bad = []
for p in glob.glob("packages/*/lib/**/*.ex", recursive=True):
    s = open(p).read()
    if "use Orbital.Artifact.Spec" not in s:
        continue
    m = re.search(r"def semantic_checks\(.*", s, re.S)
    if not m:
        continue
    for ref in re.findall(r"((?:[A-Z]\w*\.)*[A-Z]\w*)\.[a-z_]\w*\(", m.group(0)):
        last = ref.split(".")[-1]
        if last.endswith(("Contracts", "Validation")) and ref != "Orbital.Artifact.PrimitiveValidation":
            bad.append((p, ref))
for p, ref in bad:
    print(p, ref)
sys.exit(1 if bad else 0)
