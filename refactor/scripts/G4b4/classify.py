#!/usr/bin/env python3 -I
"""G4b4: classify every orbital_dynamics test file by the highest-in-DAG package whose code it needs.

Writes refactor/analysis/G4b4_test_classification.txt and a json (scratch) for the mover.
Module references are resolved through alias/import/use + FacadeCompat targets (G4a map).
"""
import re, pathlib, json, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import rewrite as RW
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
pkgs = sorted(p.name for p in pk.iterdir() if (p/'mix.exs').exists())
# module -> package
mod2pkg = {}
dm = re.compile(r'^\s*defmodule\s+([A-Z][\w.]*)', re.M)
for p in pkgs:
    for f in (pk/p/'lib').rglob('*.ex'):
        for m in dm.findall(f.read_text()):
            mod2pkg.setdefault(m, p)
    if (pk/p/'test/support').exists() and p != 'orbital_dynamics':
        for f in (pk/p/'test/support').rglob('*.ex'):
            for m in dm.findall(f.read_text()):
                mod2pkg.setdefault(m, p)
# dynamics test support modules
sup2file = {}
for f in (pk/'orbital_dynamics/test/support').rglob('*.ex'):
    for m in dm.findall(f.read_text()):
        sup2file[m] = f.relative_to(pk/'orbital_dynamics').as_posix()
for f in (pk/'orbital_dynamics/test').rglob('*.exs'):
    if not f.name.endswith('_test.exs') and f.name != 'test_helper.exs':
        for m in dm.findall(f.read_text()):
            sup2file[m] = f.relative_to(pk/'orbital_dynamics').as_posix()
mod2pkg['OrbitalDynamics'] = 'orbital_dynamics'
# deps
deps = {}
for p in pkgs:
    deps[p] = set(re.findall(r'\{:(orbital_\w+), path:', (pk/p/'mix.exs').read_text())) & set(pkgs)
def closure(p, seen=None):
    seen = seen if seen is not None else set()
    for d in deps.get(p, ()):
        if d not in seen:
            seen.add(d); closure(d, seen)
    return seen
clos = {p: closure(p) for p in pkgs}
# contract name -> owning package (specs declare `contract: "name.vN"`)
cown = {}
for p in pkgs:
    for f in (pk/p/'lib').rglob('*.ex'):
        for n in re.findall(r'^\s*contract:\s*"([a-z0-9_]+\.v\d+)"', f.read_text(), re.M):
            cown.setdefault(n, p)
lit = re.compile(r'"([a-z0-9_]+\.v\d+)"')
# facade map -> module
fm = {}
txt = (root/'refactor/analysis/G4a_facade_removed.exs').read_text()
for fn, ar, mod, f2, a2 in re.findall(r'\{:(\w+), (\d+)\} => \{([\w.]+), :(\w+), (\d+)\}', txt):
    fm.setdefault(fn, set()).add(mod)
nd = (root/'refactor/analysis/G4a_facade_removed_nondirect.exs').read_text()
ndmods = {}
for fn, src in re.findall(r'\n  \{:(\w+), \d+\} =>\n\s+"((?:[^"\\]|\\.)*)"', nd):
    ndmods.setdefault(fn, set()).update(re.findall(r'\b((?:Orbital|OrbitalDynamics)(?:\.[A-Z]\w*)+)', src))
alias_kw = re.compile(r'^\s*(?:alias|import|use|require)\s+([A-Z]\w*(?:\.[A-Z]\w*)*)(?:\.\{([^}]*)\})?(?:,\s*as:\s*([A-Z]\w*))?', re.M)
tok = re.compile(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)')
fc = re.compile(r'OrbitalDynamics\.FacadeCompat\.(\w+)')
def resolve(m):
    while m:
        if m in ('Orbital', 'OrbitalDynamics'): return None
        if m == 'OrbitalDynamics.FacadeCompat': return None
        if m in mod2pkg or m in sup2file: return m
        if '.' not in m or m in ('Orbital', 'OrbitalDynamics'): return None
        m = m.rsplit('.', 1)[0]
    return None
def analyze(path):
    s = path.read_text()
    s, manual = RW.rewrite(s); s = RW.drop_unused_schema_alias(s)
    s_nc = re.sub(r'#[^\n]*', '', s)
    s_nc = re.sub(r'defmodule\s+[A-Z][\w.]*', 'defmodule _', s_nc)
    al = {}
    for base, grp, asn in alias_kw.findall(s_nc):
        if grp:
            for g in grp.split(','):
                g = g.strip()
                if g: al[g.split('.')[-1]] = base + '.' + g
        else:
            al[asn or base.split('.')[-1]] = base
    refs = set()
    for t in tok.findall(s_nc):
        head, _, rest = t.partition('.')
        full = al[head] + ('.' + rest if rest else '') if head in al else t
        r = resolve(full)
        if r: refs.add(r)
    if re.search(r'(?<![\w.])OrbitalDynamics\.[a-z]\w*[(\s]', s_nc): refs.add('OrbitalDynamics')
    for fn in manual:
        for m in fm.get(fn, set()) | ndmods.get(fn, set()):
            r = resolve(m)
            if r: refs.add(r)
    return refs, manual, s
res = {}
for f in sorted((pk/'orbital_dynamics/test').rglob('*_test.exs')):
    rel = f.relative_to(pk/'orbital_dynamics/test').as_posix()
    refs, usefc, s = analyze(f)
    needed = set(); sup = set(); top = []
    for r in refs:
        if r in sup2file: sup.add(sup2file[r]); continue
        p = mod2pkg[r]
        if p == 'orbital_dynamics': top.append(r)
        needed.add(p)
    # support files' own needs
    seen_sf = set(); queue = [x for x in sup if x.endswith('.ex') or x.endswith('.exs')]
    while queue:
        sf = queue.pop()
        if sf in seen_sf or not (pk/'orbital_dynamics'/sf).exists(): continue
        seen_sf.add(sf)
        sf_refs, _, _ = analyze(pk/'orbital_dynamics'/sf)
        for r in sf_refs:
            if r in sup2file:
                sup.add(sup2file[r]); queue.append(sup2file[r]); continue
            needed.add(mod2pkg[r])
            if mod2pkg[r] == 'orbital_dynamics': top.append('(support) ' + r)
    for n in set(lit.findall(s)):
        if n in cown and cown[n] != 'orbital_dynamics': needed.add(cown[n])
    needed.discard('orbital_dynamics')
    # highest: package whose closure covers all others
    cand = [p for p in needed if all(q == p or q in clos[p] for q in needed)]
    if 'Code.require_file' in s or '.exs"' in s and 'support' in s: sup.add('(require_file support.exs)')
    fixture = sorted(set(re.findall(r'"((?:studies|study_results|schemas|test/fixtures|docs|benchmark_results)/[^"]*)"', s)))
    if 'Mix.Task' in s or 'Mix.Tasks' in s: fixture.append('(mix task)')
    res[rel] = dict(fixture=fixture, needed=sorted(needed), lowest=cand[0] if len(cand)==1 else (None if needed else 'none'), top=sorted(set(top)), support=sorted(sup), manual=usefc, incomparable=(len(cand)!=1 and bool(needed)))
json.dump(res, open(root/'refactor/scripts/G4b4/classification.json','w'), indent=1, sort_keys=True)
mine = {'orbital_campaign','orbital_campaign_evidence','orbital_replanning','orbital_review','orbital_cadence'}
lines = []
from collections import Counter
cnt = Counter()
for rel, d in sorted(res.items()):
    lo = d['lowest']
    if d['top'] or d['fixture']:
        dest = 'STAY(' + ('top: ' + ','.join(d['top'][:3]) if d['top'] else 'fixture: ' + ','.join(d['fixture'][:2])) + ')'
    elif False: dest = 'STAY(top: ' + ','.join(d['top'][:3]) + ')'
    elif lo in mine: dest = lo
    else: dest = 'other:' + str(lo)
    if d['incomparable']: dest = 'INCOMPARABLE ' + ','.join(d['needed'])
    d['dest'] = dest
    cnt[dest.split('(')[0]] += 1
    lines.append(f"{dest}\t{rel}\tsupport={','.join(d['support']) or '-'}\tneeded={','.join(d['needed'])}")
(root/'refactor/analysis/G4b4_test_classification.txt').write_text('# G4b4 test classification (scripts/G4b4/classify.py)\n# dest <tab> file <tab> support <tab> needed packages\n' + '\n'.join(lines) + '\n')
json.dump(res, open(root/'refactor/scripts/G4b4/classification.json','w'), indent=1, sort_keys=True)
print(cnt)
