#!/usr/bin/env python3 -I
"""G1: tables for G1_split_report.md (moved files, raised contracts, sizes, package deps, name collisions).

    G1_CACHE=... python3 -I refactor/scripts/G1/report_data.py > refactor/analysis/G1_split_tables.txt
"""
import collections, pathlib, re, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import split_model as S

files, edges = S.load(S.dump("lib"))
ORDER = S.ORDERS["recommended"]
tgt, cuts, raised = S.solve(files, edges, ORDER, 70)
LIB = S.PKG / "lib"

def n(rel): return sum(1 for _ in open(LIB / rel, errors="replace"))

print("== files that sit below their semantic home (sunk: used by lower-ranked code) ==")
groups = collections.defaultdict(list)
for f in sorted(files):
    if tgt[f] != S.pref(f) and not S.is_contract(f):
        groups[(S.pref(f), tgt[f])].append(f.replace("orbital_dynamics/", ""))
for k, v in groups.items():
    print(f"\n{k[0]} -> {k[1]}: {len(v)} files")
    for x in v: print("  ", x)

print("\n== contracts: owner preference -> final target ==")
c = collections.Counter((S.pref(f), tgt[f]) for f in files if S.is_contract(f))
for k, v in sorted(c.items()): print(f"  {k[0]:18s} -> {k[1]:18s} {v}")
print("\n== contract files that rose above their owner preference ==")
for f in sorted(files):
    if S.is_contract(f) and ORDER.index(tgt[f]) > ORDER.index(S.pref(f)):
        print(f"  {S.pref(f)[:10]:10s} -> {tgt[f]:10s} {f.replace('orbital_dynamics/contracts/', '')}")

print("\n== sizes (non-contract / contract) ==")
sz = collections.defaultdict(lambda: [0, 0, 0, 0])
for f in files:
    k = 2 if S.is_contract(f) else 0
    sz[tgt[f]][k] += 1; sz[tgt[f]][k + 1] += n(f)
for t in ORDER:
    a, b, cc, d = sz[t]
    print(f"  {t:18s} files {a+cc:5d} lines {b+d:7d}   (code {a} / {b};  contracts {cc} / {d})")

print("\n== name collisions among new module names ==")
seen = collections.defaultdict(list)
for f, mods in files.items():
    for m in mods:
        seen[S.newname(m, tgt[f])].append(m)
bad = {k: v for k, v in seen.items() if len(v) > 1}
print("  none" if not bad else "\n".join(f"  {k} <- {v}" for k, v in bad.items()))
# a module name that is both a module and a namespace prefix of a different target is fine in Elixir

print("\n== inter-target edges (all files / non-contract files) ==")
for label, pred in (("all", lambda f: True), ("non-contract", lambda f: not S.is_contract(f))):
    M = collections.Counter((tgt[f], tgt[t]) for f, t, _, _ in edges if tgt[f] != tgt[t] and pred(f))
    print(" ", label)
    for k, v in sorted(M.items()): print(f"    {k[0]:18s} -> {k[1]:18s} {v}")
