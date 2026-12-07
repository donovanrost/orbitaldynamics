#!/usr/bin/env python3
"""P5d: which evidence files are used only by higher packages (candidates to move up)?
Stage R: files whose external callers are only orbital_replanning (transitively, internal callers too).
Stage C: of the rest, files whose external callers are only campaign/replanning (internal callers in C or R).
Review sits below campaign; stage V: remaining files used (externally) only by review/campaign/replanning with
at least one review caller and internal callers in V,C,R is reported but not moved.
usage: lift_analysis.py EV_TSV EXT_TSV LIB_DIR OUT_DIR"""
import sys, collections, os
ev, ext, lib, out = sys.argv[1:5]
files = {}; rev = collections.defaultdict(set); edges = collections.defaultdict(set)
for l in open(ev):
    p = l.rstrip('\n').split('\t')
    if p[0] == 'F': files[p[1]] = p[2]
    elif p[0] == 'E': rev[p[2]].add(p[1]); edges[p[1]].add(p[2])
extp = collections.defaultdict(lambda: collections.defaultdict(set))
for l in open(ext):
    pkg, kind, src, dst, m = l.rstrip('\n').split('\t')
    if kind == 'lib': extp[dst[4:]][pkg].add(src)
LN = {f: sum(1 for _ in open(os.path.join(lib, f))) for f in files}
def lift(allowed, higher):
    cand = {f for f in files if f not in higher and set(extp[f]) <= allowed}
    ch = True
    while ch:
        ch = False
        for f in list(cand):
            ok = all(c in cand or c in higher for c in rev[f])
            if not (ok and (extp[f] or any(c in cand or c in higher for c in rev[f]))):
                cand.discard(f); ch = True
    return cand
R = lift({'orbital_replanning'}, set())
C = lift({'orbital_replanning', 'orbital_campaign'}, R)
E = set(files) - R - C
for n, s in (('replanning', R), ('campaign', C), ('remaining', E)):
    print(n, len(s), 'files', sum(LN[f] for f in s), 'lines')
    with open(os.path.join(out, f'P5d_lift_{n}.txt'), 'w') as o:
        for f in sorted(s): o.write(f'{f}\t{LN[f]}\t{files[f]}\n')
# edges from lifted into remaining, and back-edges (must be none: E -> R/C)
back = [(a, b) for a in E for b in edges[a] if b in R or b in C]
print('back edges E->R/C:', len(back))
EOF = None
