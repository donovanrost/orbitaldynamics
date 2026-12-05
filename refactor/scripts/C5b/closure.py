#!/usr/bin/env python3 -I
"""C5b: union validator-file closure of the C5b artifacts (files that must live in orbital_planning)."""
import sys, os, re
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "C4"))
import contract_closure as c
mod2file, files = c.module_files()
g = c.xref_graph()
seeds, reg_of = c.artifact_seeds(files, mod2file)
arts = [l.split("\t")[1] for l in open(os.path.join(c.ROOT, "refactor/analysis/c5b_names.txt"))] if False else \
  [l.split("\t")[1] for l in open(os.path.join(c.ROOT, "refactor/analysis/c5_batches.txt")) if l.startswith("C5b")]
def isreg(f): return f.endswith("registry_contracts.ex")
for a in arts:
    seen=set(); q=list(seeds.get(a,[])); regs=set()
    while q:
        f=q.pop()
        if f in seen: continue
        if isreg(f): regs.add(f); continue
        seen.add(f)
        q.extend(g.get(f,[]))
    print(a, "reg:", reg_of.get(a), "seeds:", sorted(seeds.get(a,[])), "closure:", len(seen))
    for f in sorted(seen): print("   ", f)
