#!/usr/bin/env python3 -I
"""G4b2: classify orbital_dynamics test files by the highest package whose code they need."""
import re, pathlib, subprocess, json, collections
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
pkgs = [p.name for p in pk.iterdir() if (p/'mix.exs').exists()]
# deps from mix.exs
deps = {}
for p in pkgs:
    s = (pk/p/'mix.exs').read_text()
    deps[p] = set(re.findall(r'\{:(orbital_\w+),\s*path:', s)) & set(pkgs)
def closure(p, seen=None):
    seen = seen if seen is not None else set()
    for d in deps.get(p, ()):
        if d not in seen:
            seen.add(d); closure(d, seen)
    return seen
clo = {p: closure(p) for p in pkgs}
# module -> package
modpkg = {}
for p in pkgs:
    if p == 'orbital_dynamics': continue
    for sub in ('lib', 'test/support'):
        for f in (pk/p/sub).rglob('*.ex'):
            for m in re.findall(r'^\s*defmodule\s+([\w.]+)', f.read_text(), re.M):
                modpkg.setdefault(m, p)
# top-package modules
top = {}
for f in (pk/'orbital_dynamics/lib').rglob('*.ex'):
    for m in re.findall(r'^\s*defmodule\s+([\w.]+)', f.read_text(), re.M):
        top[m] = 'orbital_dynamics'
for f in (pk/'orbital_dynamics/test/support').rglob('*.ex'):
    if f.name == 'facade_compat.ex': continue
    for m in re.findall(r'^\s*defmodule\s+([\w.]+)', f.read_text(), re.M):
        top[m] = 'orbital_dynamics(support)'
top.pop('OrbitalDynamics', None)
allmods = dict(modpkg); allmods.update({k: v for k, v in top.items()})
# support module source files (for transitive needs)
support_src = {}
for f in (pk/'orbital_dynamics/test/support').rglob('*.ex'):
    if f.name == 'facade_compat.ex': continue
    for m in re.findall(r'^\s*defmodule\s+([\w.]+)', f.read_text(), re.M):
        support_src[m] = f
# facade map
def load_map(path):
    txt = path.read_text()
    return re.findall(r'\{:(\w+), (\d+)\} =>\s*\{([\w.]+), :(\w+), (\d+)\}', txt)
direct = {}
for f, a, m, tf, ta in load_map(root/'refactor/analysis/G4a_facade_removed.exs'):
    direct[f] = m
nondirect = set(re.findall(r'\{:(\w+), \d+\} =>', (root/'refactor/analysis/G4a_facade_removed_nondirect.exs').read_text()))
# nondirect: modules named in source
nd_src = (root/'refactor/analysis/G4a_facade_removed_nondirect.exs').read_text()

# nondirect fn -> package set, from facade_compat.ex bodies (alias-resolved)
fc = (pk/'orbital_dynamics/test/support/facade_compat.ex').read_text()
fc_aliases = {}
for m in re.finditer(r'^\s*alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?', fc, re.M):
    fc_aliases[m.group(2) or m.group(1).split('.')[-1]] = m.group(1)
nd_needs = {}
for m in re.finditer(r'^  def (\w+)\(.*?(?=^  (?:def|defp|@doc|@spec|#)|\Z)', fc, re.M | re.S):
    body = re.sub(r'#.*', '', m.group(0))
    mods = set()
    for t in re.findall(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)', body):
        first = t.split('.')[0]
        if first in fc_aliases: t = '.'.join([fc_aliases[first]] + t.split('.')[1:])
        mods.add(t)
    nd_needs.setdefault(m.group(1), set()).update(mods)

def owner(mod):
    parts = mod.split('.')
    for i in range(len(parts), 0, -1):
        c = '.'.join(parts[:i])
        if c in allmods: return allmods[c]
    return None

def simulate(text):
    # validate_artifact delegations resolve to Orbital.Artifact.Catalog.validate (pure delegate)
    text = re.sub(r'(?<![\w.])OrbitalDynamics\.Schema\.validate_artifact\b', 'Orbital.Artifact.Catalog.validate', text)
    text = re.sub(r'(?<![\w.])OrbitalDynamics\.validate_artifact\b', 'Orbital.Artifact.Catalog.validate', text)
    if not re.search(r'(?<![\w.])Schema\.(?!validate_artifact)', text):
        text = re.sub(r'(?m)^\s*alias OrbitalDynamics\.Schema\s*$', '', text)
        text = re.sub(r'(?<![\w.])Schema\.validate_artifact\b', 'Orbital.Artifact.Catalog.validate', text)
    return text

def refs(text):
    text = simulate(text)
    text = re.sub(r'#.*', '', text)
    aliases = {}
    for m in re.finditer(r'alias\s+([\w.]+)\.\{([^}]*)\}', text):
        for x in m.group(2).split(','):
            x = x.strip()
            if x: aliases[x.split('.')[-1] if ' as:' not in x else x] = m.group(1)+'.'+x
    for m in re.finditer(r'alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?', text):
        full = m.group(1); name = m.group(2) or full.split('.')[-1]
        aliases[name] = full
    out = set()
    for m in re.finditer(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)', text):
        t = m.group(1); first = t.split('.')[0]
        if first in aliases: t = '.'.join([aliases[first]] + t.split('.')[1:])
        out.add(t)
    return out

KEPT = re.compile(r'OrbitalDynamics\.(validate_artifact|schema_validation_report|artifact_contracts|artifact_json_schema|artifact_json_schema_bundle|capability_catalog|capability_catalog_artifact|run_study)\b')
def occurrences(text):
    text = simulate(text)
    text = re.sub(r'#.*', '', text)
    aliases = {}
    for m in re.finditer(r'alias\s+([\w.]+)\.\{([^}]*)\}', text):
        for x in m.group(2).split(','):
            x = x.strip()
            if x: aliases[x.split('.')[-1]] = m.group(1)+'.'+x
    for m in re.finditer(r'alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?', text):
        aliases[m.group(2) or m.group(1).split('.')[-1]] = m.group(1)
    c = collections.Counter()
    for m in re.finditer(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)', text):
        t = m.group(1); first = t.split('.')[0]
        if first in aliases: t = '.'.join([aliases[first]] + t.split('.')[1:])
        o = owner(t)
        if o and not o.startswith('orbital_dynamics'): c[o] += 1
    for fn in re.findall(r'FacadeCompat\.(\w+)', text):
        if fn in direct:
            o = owner(direct[fn])
            if o: c[o] += 1
    return c

def classify(f, seen=None):
    text = f.read_text()
    need = collections.Counter()
    seen = seen if seen is not None else set()
    own = set(re.findall(r'^\s*defmodule\s+([\w.]+)', text, re.M))
    if KEPT.search(simulate(text)): need['orbital_dynamics'] += 1
    for t in refs(text):
        if t in own: continue
        o = owner(t)
        if o and o.startswith('orbital_dynamics(support)'):
            m = max((k for k in support_src if t == k or t.startswith(k+'.')), key=len, default=None)
            if m and m not in seen:
                seen.add(m)
                need.update(classify(support_src[m], seen))
        elif o: need[o] += 1
    for fn in re.findall(r'FacadeCompat\.(\w+)', text):
        if fn in direct:
            o = owner(direct[fn]); 
            if o: need[o] += 1
        elif fn in nondirect:
            need['<nondirect:%s>' % fn] += 1
            for t in nd_needs.get(fn, ()):
                o = owner(t)
                if o: need[o] += 1
    return need

rows = []
for f in sorted((pk/'orbital_dynamics/test').rglob('*_test.exs')):
    rel = f.relative_to(pk/'orbital_dynamics')
    need = classify(f)
    rows.append((str(rel), need))
json.dump({str(r): dict(n) for r, n in rows}, open('/tmp/g4b2_need.json', 'w'))
MINE = {'orbital_lineage','orbital_governance','orbital_activity','orbital_timeline','orbital_link','orbital_resources','orbital_contacts'}
def verdict(need):
    real = {k for k in need if not k.startswith('<') and not k.startswith('orbital_dynamics')}
    topneed = any(k.startswith('orbital_dynamics') for k in need)
    maxi = {p for p in real if not any(p != q and p in clo[q] for q in real)}
    if not maxi:
        return 'TOP-ONLY' if topneed else 'NONE', maxi
    if maxi <= MINE | set().union(*[clo[m] for m in MINE]):
        pass
    mine_closure = set().union(*[clo[m] for m in MINE]) | MINE
    if not maxi <= mine_closure:
        return 'OTHER-GROUP', maxi
    if not (maxi & MINE):
        return 'OTHER-GROUP', maxi   # only foundation/artifact etc.: G4b1 domain
    if topneed: return 'STAY-MINE', maxi
    if len(maxi) == 1: return 'MOVE:' + next(iter(maxi)), maxi
    return 'STAY-MINE', maxi
out = []
for rel, need in rows:
    v, maxi = verdict(need)
    occ = occurrences((pk/'orbital_dynamics'/rel).read_text())
    for q in ('orbital_foundation','orbital_artifact','orbital_assurance'): occ.pop(q, None)
    dom = occ.most_common(1)[0][0] if occ else '-'
    if v == 'OTHER-GROUP' and dom in MINE: v = 'STAY-MINE'
    elif v == 'STAY-MINE' and dom not in MINE: v = 'OTHER-GROUP'
    nd = sorted(k[len('<nondirect:'):-1] for k in need if k.startswith('<'))
    out.append(f"{v}\t{rel}\t{dom}\t{','.join(sorted(maxi))}\t{' '.join(nd)}")
(root/'refactor/analysis/G4b2_test_classification.txt').write_text(
 "# verdict\tfile\tmaximal packages needed\tnondirect facade fns (resolved by hand)\n"
 "# MOVE:<pkg> = moves to that package; STAY-MINE = my package(s) but needs top code (Schema/Validation/...): retarget in place;\n"
 "# OTHER-GROUP = needs a package owned by G4b1/G4b3 (not touched); NONE/TOP-ONLY = no package code\n" + '\n'.join(sorted(out)) + '\n')
print(collections.Counter(l.split('\t')[0] for l in out))
