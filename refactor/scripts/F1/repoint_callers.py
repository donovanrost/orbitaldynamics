#!/usr/bin/env python3 -I
"""F1 step 4: repoint Timeline.normalize_activit*/operational_timeline_row/timeline_identity/activity_context callers."""
import os, re
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
pat = re.compile(r"(?<![A-Za-z0-9_.])(?:OrbitalDynamics\.)?Timeline\.(normalize_activit(?:y|ies)|operational_timeline_row|timeline_identity|activity_context)\b")
skip = os.path.join(ROOT, "packages/orbital_planning/lib/orbital_dynamics/timeline.ex")
n = 0
for dp, dn, fn in os.walk(os.path.join(ROOT, "packages")):
    dn[:] = [d for d in dn if d not in ("_build", "deps", ".git")]
    for f in fn:
        if not f.endswith((".ex", ".exs")): continue
        p = os.path.join(dp, f)
        if p == skip: continue
        s = open(p).read(); t = pat.sub(lambda m: "OrbitalDynamics.Activity.Normalize." + m.group(1), s)
        if t != s: open(p, "w").write(t); n += 1; print(os.path.relpath(p, ROOT))
print(n)
