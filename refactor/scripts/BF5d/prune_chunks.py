#!/usr/bin/env python3
"""BF5d: remove `|> prim(...)` pipeline chunks (balanced parens, any line span) for the given
primitives from a Checks/Contracts module. usage: prune_chunks.py FILE prim[,prim...]"""
import re, sys
f, prims = sys.argv[1], sys.argv[2].split(",")
s = open(f).read()
pat = re.compile(r"^[ ]+\|> (%s)\(" % "|".join(prims), re.M)
n = 0
while True:
    m = pat.search(s)
    if not m: break
    i, depth = m.end(), 1
    while depth:
        c = s[i]
        depth += (c == "(") - (c == ")")
        i += 1
    s = s[:m.start()] + s[i + 1:]  # drop trailing newline
    n += 1
open(f, "w").write(s)
print(f, "removed", n)
