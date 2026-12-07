#!/usr/bin/env python3 -I
"""P5g: delete named top-level functions (all clauses, with preceding @doc/@spec/comments) from an Elixir file.
usage: delfuns.py FILE name[/arity] ..."""
import re, sys
f = sys.argv[1]
names = set(sys.argv[2:])
lines = open(f).read().split("\n")
starts = [i for i, l in enumerate(lines) if re.match(r"  (def|defp) ", l)]
out_del = set()
for si, s in enumerate(starts):
    m = re.match(r"  defp? (\w+[?!]?)(?:\(|,| )", lines[s])
    name = m.group(1)
    if name not in names:
        continue
    end = starts[si + 1] if si + 1 < len(starts) else len(lines)
    # clause body ends at the last non-blank line before next def/attr/comment block
    j = end
    while j > s and (lines[j - 1].strip() == "" or lines[j - 1].lstrip().startswith("#") or re.match(r"  @(doc|spec|impl)", lines[j - 1])):
        j -= 1
    # include preceding comments/doc lines of this clause
    k = s
    while k > 0 and (lines[k - 1].lstrip().startswith("#") or re.match(r"  @(doc|spec)", lines[k - 1])):
        k -= 1
    for x in range(k, j):
        out_del.add(x)
    # drop one following blank
    if j < len(lines) and lines[j].strip() == "":
        out_del.add(j)
open(f, "w").write("\n".join(l for i, l in enumerate(lines) if i not in out_del))
print("deleted lines:", len(out_del))
