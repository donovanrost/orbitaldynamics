#!/usr/bin/env python3 -I
"""A1: give test modules that implement the id-bearing behaviours an `id/0`."""
import re, pathlib, subprocess

BEH = r"OrbitalDynamics\.(Propagator|Environment\.Provider|EventDetector|MissionAnalysis\.(Model|Path\.Check|Resource\.Generation|Resource\.Model|Scheduling\.Strategy))"
files = subprocess.run(["git", "ls-files", "packages", "apps"], capture_output=True, text=True).stdout.split()
for f in files:
    if not f.endswith((".exs", ".ex")) or "/deps/" in f or "/test/" not in f:
        continue
    p = pathlib.Path(f)
    lines = p.read_text().split("\n")
    out, n, changed = [], 0, False
    for i, l in enumerate(lines):
        out.append(l)
        m = re.match(rf"(\s*)@behaviour {BEH}\s*$", l)
        if m:
            nxt = "\n".join(lines[i + 1 : i + 12])
            if re.search(r"def id\b", nxt):
                continue
            n += 1
            stem = p.stem.replace("_test", "")
            ind = m.group(1)
            out.append(f'{ind}def id, do: "test.{stem}.{n}"')
            changed = True
    if changed:
        p.write_text("\n".join(out))
