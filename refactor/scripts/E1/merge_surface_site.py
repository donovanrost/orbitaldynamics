#!/usr/bin/env python3 -I
"""E1 step 2: rewrite Target / GroundStation references to SurfaceSite (replayable)."""
import re, subprocess, sys

files = subprocess.check_output(
    ["git", "ls-files", "packages/*.ex", "packages/*.exs", "apps/*.ex", "apps/*.exs"], text=True).split()
SKIP = {"packages/orbital_core/lib/orbital_dynamics/target.ex",
        "packages/orbital_core/lib/orbital_dynamics/ground_station.ex"}
TOK = r"(?:Target|GroundStation)"

def alias_block(m):
    body = m.group(2)
    if not re.search(r"\b%s\b" % TOK, body):
        return m.group(0)
    items = [i.strip() for i in body.split(",") if i.strip()]
    out = []
    for i in items:
        i = "SurfaceSite" if re.fullmatch(TOK, i) else i
        if i not in out:
            out.append(i)
    return m.group(1) + "{" + ", ".join(out) + "}"

for f in files:
    if f in SKIP:
        continue
    s = o = open(f).read()
    s = re.sub(r"(alias OrbitalDynamics\.)\{([^}]*)\}", lambda m: alias_block(re.match(r"(.*?)\{(.*)\}", m.group(0), re.S) and type("M", (), {"group": lambda self, n, m=m: [m.group(0), m.group(1), m.group(2)][n]})()), s)
    s = re.sub(r"alias OrbitalDynamics\.%s\b(?!\.)" % TOK, "alias OrbitalDynamics.SurfaceSite", s)
    s = re.sub(r"%%(OrbitalDynamics\.)?%s\{" % TOK, lambda m: "%" + (m.group(1) or "") + "SurfaceSite{", s)
    s = re.sub(r"\b%s\.(new!|t\(\))" % TOK, r"SurfaceSite.\1", s)
    s = re.sub(r"(?<![\w\"])OrbitalDynamics\.%s\b(?![\w\"])" % TOK, "OrbitalDynamics.SurfaceSite", s)
    if s != o:
        open(f, "w").write(s)
        print(f)
