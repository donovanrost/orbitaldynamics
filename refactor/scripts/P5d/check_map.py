#!/usr/bin/env python3
"""P5d: validate P5d_module_map.exs. Checks
 1. every evidence module is mapped, new names are unique and collide with no existing module;
 2. no file-level edge points upward (order evidence < review < campaign < replanning), counting the evidence-internal
    graph and the references from other packages into evidence;
 3. the package graph (packages.exs + the proposed extra deps) is acyclic;
 4. the Orbital.* namespace roots used by each moved group lie in the transitive closure of the target package's deps;
 5. informational: edge counts between candidate sub-clusters of the staying core (cycle test for a further split).
usage: check_map.py EV_TSV EXT_TSV MAP_EXS OUT_TXT"""
import sys, os, re, collections, subprocess, glob, json
ev, ext, mp, outp = sys.argv[1:5]
LIB = 'packages/orbital_campaign_evidence/lib'
out = []
def say(*a):
    s = ' '.join(str(x) for x in a); print(s); out.append(s)
M = {}
for l in open(mp):
    m = re.match(r'\s*(Orbital[\w.]*) => \{:(\w+), (Orbital[\w.]*)\}', l)
    if m: M[m.group(1)] = (m.group(2), m.group(3))
files = {}; edges = collections.defaultdict(set)
for l in open(ev):
    p = l.rstrip('\n').split('\t')
    if p[0] == 'F': files[p[1]] = p[2].split(',')
    elif p[0] == 'E': edges[p[1]].add(p[2])
allmods = [m for ms in files.values() for m in ms]
say('modules in evidence:', len(allmods), 'mapped:', len(M), 'unmapped:', len([m for m in allmods if m not in M]))
news = [v[1] for v in M.values()]
say('duplicate new names:', len(news) - len(set(news)))
existing = set()
for p in glob.glob('packages/*/lib/**/*.ex', recursive=True):
    if '/orbital_campaign_evidence/' in p: continue
    for m in re.findall(r'^\s*defmodule (Orbital[\w.]*)', open(p).read(), re.M): existing.add(m)
coll = [n for o, (pk, n) in M.items() if pk != 'orbital_campaign_evidence' and (n in existing)]
say('collisions with existing modules in other packages:', len(coll), coll[:5])
# also prefix collisions: a new module name that is a namespace-prefix of an existing module is fine, but a
# mapped name equal to an existing module is not (checked above).
RANK = {'orbital_campaign_evidence': 0, 'orbital_review': 1, 'orbital_campaign': 2, 'orbital_replanning': 3}
pk = {f: M[ms[0]][0] for f, ms in files.items()}
up = [(a, b) for a in edges for b in edges[a] if RANK[pk[a]] < RANK[pk[b]]]
say('internal file edges pointing upward:', len(up), up[:5])
bad = 0
for l in open(ext):
    pkg, kind, src, dst, m = l.rstrip('\n').split('\t')
    if kind != 'lib': continue
    if RANK.get(pkg, 99) < RANK[pk[dst[4:]]]: bad += 1; say('  upward external edge', pkg, src, '->', dst)
say('external lib edges pointing upward (consumer package below target package):', bad)
# package graph
ev_out = subprocess.run(['elixir', '-e', 'for {p, o} <- elem(Code.eval_file("packages.exs"), 0), do: IO.puts("#{p}\\t#{inspect(o[:deps])}")'],
                        capture_output=True, text=True).stdout
deps = {}
for l in ev_out.strip().split('\n'):
    p, d = l.split('\t'); deps[p] = re.findall(r':(\w+)', d) if d.startswith('[') else []
# proposed changes: none needed on the edge set (see roots check); record the current ones
def closure(p, seen=None):
    seen = set() if seen is None else seen
    for d in deps.get(p, []):
        if d not in seen: seen.add(d); closure(d, seen)
    return seen
def cyc():
    state = {}
    def dfs(p, path):
        state[p] = 1
        for d in deps.get(p, []):
            if state.get(d) == 1: return path + [p, d]
            if d not in state:
                r = dfs(d, path + [p])
                if r: return r
        state[p] = 2
    for p in deps:
        if p not in state:
            r = dfs(p, [])
            if r: return r
say('package dependency cycle in packages.exs (unchanged by the proposal):', cyc() or 'none')
# roots used by each moved group
def snake(s): return 'orbital_' + re.sub(r'(?<!^)(?=[A-Z])', '_', s).lower()
roots = collections.defaultdict(collections.Counter)
for f, ms in files.items():
    src = open(os.path.join(LIB, f)).read()
    for r in re.findall(r'\bOrbital\.([A-Z][A-Za-z0-9]*)', src):
        p = snake(r)
        if p in deps and p != 'orbital_campaign_evidence': roots[pk[f]][p] += 1
        elif p == 'orbital_campaign_evidence': roots[pk[f]]['orbital_campaign_evidence'] += 1
target_deps = {'orbital_campaign_evidence': deps['orbital_campaign_evidence'], 'orbital_review': deps['orbital_review'],
               'orbital_campaign': deps['orbital_campaign'], 'orbital_replanning': deps['orbital_replanning']}
for t in RANK:
    cl = closure(t) | {t}
    # moved code uses own-package namespace via its new name; map evidence refs to the evidence package (a dep of all)
    used = set(roots[t]) - {'orbital_campaign_evidence'}
    miss = sorted(u for u in used if u not in cl and u != {'orbital_review': 'orbital_review'}.get(u))
    say(f'roots used by files assigned to {t}: {dict(roots[t])}')
    say(f'  not in the transitive closure of {t} deps ({sorted(cl)}):', miss or 'none')
say('closure orbital_replanning ->', sorted(closure('orbital_replanning')))
# informational: sub-clusters of the staying core
stay = [f for f in files if pk[f] == 'orbital_campaign_evidence']
def grp(f):
    r = f.split('/')[2:]
    if r[0] == 'families': return 'families'
    if r[0] in ('common', 'feedback'): return 'common+feedback'
    if r[0] == 'candidate_refresh': return 'candidate_refresh'
    if r[0] == 'contracts': return 'contracts'
    return 'top'
cnt = collections.Counter(); lc = collections.Counter(); nf = collections.Counter()
for f in stay:
    lc[grp(f)] += sum(1 for _ in open(os.path.join(LIB, f))); nf[grp(f)] += 1
    for b in edges[f]:
        if b in stay and grp(b) != grp(f): cnt[(grp(f), grp(b))] += 1
say('staying core by group (files, lines):', {g: (nf[g], lc[g]) for g in nf})
say('cross-group file edges in the staying core (from -> to):', dict(cnt))
open(outp, 'w').write('\n'.join(out) + '\n')
