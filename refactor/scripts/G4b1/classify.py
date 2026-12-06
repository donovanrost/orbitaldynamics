#!/usr/bin/env python3 -I
"""G4b1: classify orbital_dynamics tests by the package that owns the code they need.

Writes refactor/analysis/G4b1_test_classification.txt. A test's owner = the package among the
needed ones that (transitively) depends on all the others; else 'STAY' (needs top-package code
or mixed incomparable packages).
"""
import re, pathlib, collections, sys
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
pkgs = sorted(p.name for p in pk.iterdir() if p.is_dir())
deps = {}
for p in pkgs:
    t = (pk/p/'mix.exs').read_text()
    deps[p] = set(re.findall(r'\{:(orbital_[a-z_]+)', t)) & set(pkgs)
def closure(p, seen=None):
    seen = seen if seen is not None else set()
    for d in deps[p]:
        if d not in seen:
            seen.add(d); closure(d, seen)
    return seen
clo = {p: closure(p) for p in pkgs}
# module -> package
mod2pkg = {}
for p in pkgs:
    for sub in ('lib','test/support'):
        for f in (pk/p/sub).rglob('*.ex'):
            for m in re.findall(r'^\s*defmodule\s+([\w.]+)', f.read_text(), re.M):
                mod2pkg[m] = p
mods_sorted = sorted(mod2pkg, key=len, reverse=True)
def pkg_of(tok):
    # longest module prefix match
    parts = tok.split('.')
    while len(parts) > 1:
        c = '.'.join(parts)
        if c in mod2pkg: return mod2pkg[c]
        parts.pop()
    return None
# facade maps
def load_map(path):
    txt = (root/path).read_text()
    return txt
direct = {}
for m in re.finditer(r'\{:(\w+[!?]?), (\d+)\} => \{([\w.]+), :(\w+[!?]?), (\d+)\}', load_map('refactor/analysis/G4a_facade_removed.exs')):
    direct[m.group(1)] = direct.get(m.group(1), set()) | {m.group(3)}
fc = (root/'packages/orbital_dynamics/test/support/facade_compat.ex').read_text()
aliases = {}
for m in re.finditer(r'^\s*alias ([\w.]+)(?:, as: (\w+))?', fc, re.M):
    aliases[m.group(2) or m.group(1).split('.')[-1]] = m.group(1)
nd_txt = load_map('refactor/analysis/G4a_facade_removed_nondirect.exs')
nondirect = {}
for m in re.finditer(r'\{:(\w+[!?]?), \d+\} =>\n\s+"(.*)",?\n', nd_txt):
    src = m.group(2)
    s = set()
    for tok in re.findall(r'\b([A-Z][\w]*(?:\.[A-Z][\w]*)*)\b', src):
        first = tok.split('.')[0]
        full = aliases.get(first, first) + tok[len(first):]
        s.add(full)
    nondirect.setdefault(m.group(1), set()).update(s)
def needed(text):
    mods = set()
    for tok in re.findall(r'(?<![\w.])((?:Mix\.Tasks\.)?(?:Orbital|OrbitalDynamics)(?:\.[A-Z]\w*)+)', text):
        mods.add(tok)
    # multi-alias: alias Orbital.Foo.{A, B}
    for m in re.finditer(r'alias ((?:Orbital|OrbitalDynamics)[\w.]*)\.\{([^}]*)\}', text):
        for x in re.split(r'[,\s]+', m.group(2)):
            if x: mods.add(m.group(1)+'.'+x.split('.')[0])
    pk_set = set(); notes = []
    own = set(re.findall(r'defmodule\s+([\w.]+)', text))
    mods -= own
    if re.search(r'(?<![\w.])OrbitalDynamics\.(?!FacadeCompat)[a-z_]\w*[!?]?\(', text): pk_set.add('orbital_dynamics')
    for m in mods:
        if m == 'OrbitalDynamics.FacadeCompat': continue
        p = pkg_of(m)
        if p: pk_set.add(p)
        elif m.startswith('OrbitalDynamics') or m.startswith('Orbital.'):
            notes.append('?'+m)
    for fn in re.findall(r'FacadeCompat\.(\w+[!?]?)', text):
        if fn in direct:
            for m in direct[fn]:
                p = pkg_of(m); pk_set.add(p or 'orbital_dynamics')
        elif fn in nondirect:
            for m in nondirect[fn]:
                p = pkg_of(m)
                if p: pk_set.add(p)
        else:
            notes.append('!fc:'+fn)
    # top-package modules
    return pk_set, notes
def owner(s):
    s = set(s)
    if not s: return None
    cands = [p for p in s if s - {p} <= clo.get(p, set())]
    return cands[0] if len(cands)==1 else ('MIXED' if not cands else cands[0])
MINE = {'orbital_artifact','orbital_foundation','orbital_astro','orbital_events','orbital_propagators_nx','orbital_orbit_data','orbital_optimization','orbital_studies','orbital_assurance','orbital_mission_analysis','orbital_mission_reference','orbital_mission_verification','orbital_reflector','orbital_bench','orbital_evidence'}
G2 = {'orbital_governance','orbital_activity','orbital_timeline','orbital_link','orbital_resources','orbital_contacts'}
G3 = {'orbital_campaign','orbital_evidence','orbital_replanning','orbital_review','orbital_cadence','orbital_campaign_evidence','orbital_lineage'}
G3 -= {'orbital_evidence'}  # orbital_evidence is G4b1 per brief (one package each)
rows = []
for f in sorted((pk/'orbital_dynamics/test').rglob('*.exs')):
    rel = f.relative_to(pk/'orbital_dynamics')
    if f.name == 'test_helper.exs': continue
    text = f.read_text()
    s, notes = needed(text)
    nontop = s - {'orbital_dynamics'}
    top = 'orbital_dynamics' in s
    uses_fix = bool(re.search(r'fixtures|test/support|TestSupport|CandidateRefresh|HandoffManifest|OperatorReview|TimelineFeedbackReport', text))
    o = owner(nontop)
    if not nontop: grp = 'NONE'
    elif o and o != 'MIXED':
        grp = 'G4b1' if o in MINE else 'G4b2' if o in G2 else 'G4b3'
    else:
        grp = 'UNCLAIMED(incomparable)'
    rows.append((grp, 'STAY' if top else 'MOVE', o, str(rel), ','.join(sorted(s)), ' '.join(notes)))
out = ['\t'.join(str(x) for x in r) for r in rows]
(root/'refactor/analysis/G4b1_test_classification.txt').write_text('# group\tmove/stay(top code)\towner\tfile\tpackages\tnotes\n'+'\n'.join(out)+'\n')
import collections
print(collections.Counter((r[0], r[1]) for r in rows))
