#!/usr/bin/env python3
import re, os, sys, collections
sys.path.insert(0, os.path.dirname(__file__))
import assign
LIB = assign.LIB
mods = {}   # module -> file
text = {}
for f in assign.files:
    t = open(f"{LIB}/{f}").read(); text[f] = t
    for m in re.findall(r"^\s*defmodule\s+([\w.]+)", t, re.M): mods[m] = f
def refs(t):
    out = set(re.findall(r"OrbitalDynamics(?:\.[A-Z]\w*)+", t))
    for m in re.finditer(r"alias\s+(OrbitalDynamics[\w.]*)\.\{([^}]*)\}", t):
        for s in m.group(2).split(","):
            s = s.strip().split(" as ")[0].strip()
            if s: out.add(m.group(1)+"."+s)
    return out
def resolve(r):
    parts = r.split(".")
    while parts:
        n = ".".join(parts)
        if n in mods: return n
        parts.pop()
    return None
def run(pkgmap):
    edges = collections.defaultdict(lambda: collections.defaultdict(set))
    for f,t in text.items():
        a = pkgmap(f)
        for r in refs(t):
            m = resolve(r)
            if not m or mods[m]==f: continue
            b = pkgmap(mods[m])
            if a!=b: edges[a][b].add((f, m))
    return edges
if __name__=="__main__":
    e = run(assign.pkg_of)
    for a in e:
        print(a, "->", {b: len(s) for b,s in e[a].items()})
