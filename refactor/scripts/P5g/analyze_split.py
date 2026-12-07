#!/usr/bin/env python3 -I
"""P5g: analyse a contract module's top-level items for splitting (call graph, sizes).
usage: analyze_split.py FILE"""
import re, sys, collections
f = sys.argv[1]
lines = open(f).read().split("\n")
# top-level item boundaries: lines at indent 2 starting with def/defp/@attr
idx = [i for i, l in enumerate(lines) if re.match(r"  (defp?|@[a-z_]+) ", l) or re.match(r"  (defp?) ", l)]
# header = lines before first
items = []  # (kind, name, arity-agnostic, start, end)
for n, s in enumerate(idx):
    e = idx[n + 1] if n + 1 < len(idx) else max(i for i, l in enumerate(lines) if l == "end")  # last line 'end'
    # extend start up over preceding comments
    st = s
    while st > 0 and lines[st - 1].lstrip().startswith("#") and lines[st-1].startswith("  #"):
        st -= 1
    m = re.match(r"  (defp?|@)\s*(\w+[?!]?)", lines[s])
    kind = "attr" if lines[s].startswith("  @") else "fun"
    items.append(dict(kind=kind, name=m.group(2), start=st, line=s))
for n, it in enumerate(items):
    it["end"] = items[n + 1]["start"] if n + 1 < len(items) else max(i for i, l in enumerate(lines) if l == "end")
funs = collections.defaultdict(list)
attrs = collections.defaultdict(list)
for it in items:
    (funs if it["kind"] == "fun" else attrs)[it["name"]].append(it)
def text(it): return "\n".join(lines[it["start"]:it["end"]])
body_of = {n: "\n".join(text(i) for i in its) for n, its in funs.items()}
calls = {}
for n, b in body_of.items():
    c = set()
    for m in re.finditer(r"(?<![\w.])(\w+[?!]?)\(", b):
        if m.group(1) in funs and m.group(1) != n: c.add(m.group(1))
    for m in re.finditer(r"&(\w+[?!]?)/\d", b):
        if m.group(1) in funs and m.group(1) != n: c.add(m.group(1))
    calls[n] = c
attr_use = {n: {a for a in attrs if re.search(r"@%s\b" % a, b)} for n, b in body_of.items()}
if __name__ == "__main__":
    print("funs", len(funs), "attrs", len(attrs), "lines", len(lines))
    sz = {n: sum(i["end"] - i["start"] for i in its) for n, its in funs.items()}
    # pipeline steps = first-level calls inside validate
    print("validate calls:", sorted(calls["validate"]))
    for n in sorted(sz, key=lambda x: -sz[x])[:25]: print(sz[n], n)
