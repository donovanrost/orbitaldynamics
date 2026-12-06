#!/usr/bin/env python3
"""BF5d: replace stale "Transitional bridge" comment blocks in spec files with one line, and
reword the `layers.exs` "bridged specs call" comments."""
import glob, re
NEW = "  # Cross-field checks live in `Checks`; the primitive field checks derived above run first.\n"
n = 0
for p in glob.glob("packages/*/lib/**/*.ex", recursive=True):
    s = open(p).read()
    if "Transitional bridge" not in s:
        continue
    lines = s.splitlines(keepends=True)
    out, i = [], 0
    while i < len(lines):
        if lines[i].lstrip().startswith("# Transitional bridge"):
            while i < len(lines) and lines[i].lstrip().startswith("#"):
                i += 1
            out.append(NEW)
            n += 1
        else:
            out.append(lines[i]); i += 1
    open(p, "w").write("".join(out))
for p in glob.glob("packages/*/layers.exs"):
    s = open(p).read()
    t = s.replace("Hand-written contract validators the bridged specs still call (C5 follow-up: split them).",
                  "Hand-written contract validators that spec `Checks` modules call.")
    if t != s: open(p, "w").write(t)
print(n)
