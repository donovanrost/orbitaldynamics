#!/usr/bin/env python3 -I
"""P5a: move classified tests and their support out of orbital_dynamics (git mv + text rewrite).

Run after classify.py on a clean tree. Steps: place support files; move tests (module renamed
into the receiving package's namespace, file path derived from the module like R3); fix
`Path.expand(.., __DIR__)` depths; link fixture directories; update mix.exs (elixirc_paths of
the receivers and of dynamics, dev-only test deps). Prints a summary; writes moved.json.
"""
import json, re, pathlib, subprocess, sys, os
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import rewrite as RW
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
TOP = 'orbital_dynamics'
dyn = pk/TOP
NS = {'orbital_campaign': 'Orbital.Campaign', 'orbital_bench': 'Orbital.Bench', 'orbital_replanning': 'Orbital.Replanning', 'orbital_contacts': 'Orbital.Contacts',
      'orbital_timeline': 'Orbital.Timeline', 'orbital_governance': 'Orbital.Governance', 'orbital_studies': 'Orbital.Studies',
      'orbital_orbit_data': 'Orbital.OrbitData', 'orbital_resources': 'Orbital.Resources', 'orbital_campaign_evidence': 'Orbital.CampaignEvidence',
      'orbital_artifact': 'Orbital.Artifact', 'orbital_astro': 'Orbital.Astro', 'orbital_optimization': 'Orbital.Optimization',
      'orbital_lineage': 'Orbital.Lineage', 'orbital_activity': 'Orbital.Activity', 'orbital_link': 'Orbital.Link',
      'orbital_review': 'Orbital.Review', 'orbital_cadence': 'Orbital.Cadence', 'orbital_assurance': 'Orbital.Assurance',
      'orbital_events': 'Orbital.Events', 'orbital_foundation': 'Orbital.Foundation', 'orbital_propagators_nx': 'Orbital.Propagators'}
res = json.load(open(root/'refactor/scripts/P5l/classification.json'))
sup_needs = json.load(open(root/'refactor/scripts/P5l/support_needs.json'))
def git(*a): subprocess.run(['git', '-C', str(root), *a], check=True)
# ---- dependency data (same as classify.py)
pkgs = sorted(p.name for p in pk.iterdir() if (p/'mix.exs').exists())
deps = {p: set(re.findall(r'\{:(orbital_\w+), path:', (pk/p/'mix.exs').read_text())) & set(pkgs) for p in pkgs}
devonly = set(re.findall(r'\{:(orbital_\w+),\s*dev_only: true', (root/'packages.exs').read_text()))
def closure(p, seen=None):
    seen = seen if seen is not None else set()
    for d in deps.get(p, ()):
        if d not in seen: seen.add(d); closure(d, seen)
    return seen
clos = {p: closure(p) for p in pkgs}
def can_host(d, needed):
    if d == TOP or d in devonly or d == 'orbital_fixtures': return False
    return all(q == d or q in clos[d] or (q in devonly and d not in clos[q]) for q in needed)
# ---- support placement
text = lambda rel: (dyn/rel).read_text()
sup_users = {}   # support file -> set of dests (tests) ; support->support users added below
for rel, d in res.items():
    for s in d['support']:
        sup_users.setdefault(s, set()).add(d['dest'])
mod_re = re.compile(r'^\s*defmodule\s+([A-Z][\w.]*)', re.M)
sup_mod2file = {}
for f in (dyn/'test/support').rglob('*.ex'):
    for m in mod_re.findall(f.read_text()): sup_mod2file[m] = f.relative_to(dyn).as_posix()
# support -> supports it references (alias/import/use resolved like classify.py; a file X.ex owns the files under X/)
alias_kw = re.compile(r'^\s*(?:alias|import|use|require)\s+([A-Z]\w*(?:\.[A-Z]\w*)*)(?:\.\{([^}]*)\})?(?:,\s*as:\s*([A-Z]\w*))?', re.M)
tok = re.compile(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)')
def sup_of(m):
    while m:
        if m in sup_mod2file: return sup_mod2file[m]
        if '.' not in m: return None
        m = m.rsplit('.', 1)[0]
def refs_of(t):
    t = re.sub(r'#[^\n]*', '', t)
    t = re.sub(r'defmodule\s+[A-Z][\w.]*', 'defmodule _', t)
    al = {}
    for base, grp, asn in alias_kw.findall(t):
        if grp:
            for g in grp.split(','):
                g = g.strip()
                if g: al[g.split('.')[-1]] = base + '.' + g
        else:
            al[asn or base.split('.')[-1]] = base
    out = set()
    for x in tok.findall(t):
        head, _, rest = x.partition('.')
        full = al[head] + ('.' + rest if rest else '') if head in al else x
        r = sup_of(full)
        if r: out.add(r)
    return out
sup_refs = {}
for f in (dyn/'test/support').rglob('*.ex'):
    sup_refs[f.relative_to(dyn).as_posix()] = None
for s_ in list(sup_refs):
    sup_refs[s_] = refs_of(text(s_)) - {s_}
    d_ = s_[:-3] + '/'
    sup_refs[s_] |= {o for o in sup_refs if o.startswith(d_)}
all_sup = sorted(sup_refs)
for s_ in all_sup: sup_users.setdefault(s_, set())
# users of a support: tests + other supports (transitively)
all_sup = sorted(sup_refs)
users = {s: set(sup_users.get(s, ())) for s in all_sup}
changed = True
while changed:
    changed = False
    for s in all_sup:
        for t in sup_refs[s]:
            before = len(users[t]); users[t] |= users[s]
            if len(users[t]) != before: changed = True
def needs_of(s):
    n = set(sup_needs.get(s, ()))
    for t in sup_refs[s]: n |= needs_of(t)
    return n
place = {}
for s in all_sup:
    u = users[s] - {'STAY'}
    if not u: continue   # used only by staying tests (or unused): stays
    cands = [d for d in pkgs if can_host(d, needs_of(s)) and all(x == d or d in clos[x] for x in u)]
    if u == {'orbital_bench'}: cands = ['orbital_bench']
    if not cands:
        cands = [d for d in u if len(u) == 1]
    if cands: place[s] = min(cands, key=lambda d: (len(clos[d]), d))
    else: print('NO HOST for support', s, sorted(u), sorted(needs_of(s)))
# supports used by a placed support must be placed too, not below the placed one's closure
# ---- moves
SUP_PATH_ROOT = 'test/support/'
extra_paths = {}   # package -> set of support package dirs to add
link_dirs = {}
dev_deps = {}
moved = {}
def snake(s): return re.sub(r'(?<=[a-z0-9])(?=[A-Z])', '_', s).lower()
def newmod(old, dest):
    rest = old[len('OrbitalDynamics'):] if old.startswith('OrbitalDynamics') else '.' + old
    return NS[dest] + rest
def link_need(t):
    return [d for d in ('study_results', 'studies', 'schemas') if re.search(r'"' + d + r'["/]|\b' + d + r'/', t)]
REQ = re.compile(r'^\s*Code\.require_file\("[^"]*support\.exs", __DIR__\)\n', re.M)
PEXP = re.compile(r'Path\.expand\("((?:\.\./)+)([^"]*)", __DIR__\)')
def fix_paths(t, old_dir, new_dir, dest):
    def f(m):
        target = os.path.normpath(os.path.join(old_dir, m.group(1) + m.group(2)))
        top_rel = os.path.relpath(target, dyn)
        if top_rel.startswith('..'): return m.group(0)
        new_target = pk/dest/top_rel
        return 'Path.expand("%s", __DIR__)' % os.path.relpath(new_target, new_dir)
    return PEXP.sub(f, t)
for s, d in place.items():
    src = dyn/s
    dst = pk/d/s
    dst.parent.mkdir(parents=True, exist_ok=True)
    git('mv', str(src), str(dst))
    t = RW.drop_unused_schema_alias(RW.rewrite(dst.read_text()))
    dst.write_text(t)
    for x in link_need(t): link_dirs.setdefault(d, set()).add(x)
# receivers of placed supports need the support dir on their elixirc_paths; also dynamics
for s, d in place.items():
    for u in users[s]:
        tgt = TOP if u == 'STAY' else u
        if tgt != d: extra_paths.setdefault(tgt, set()).add(d)
for s, d in place.items():
    for t in sup_refs[s]:
        if t in place and place[t] != d: extra_paths.setdefault(d, set()).add(place[t])
changed = True
while changed:   # a support dir pulls in the dirs its own supports need
    changed = False
    for q in list(extra_paths):
        for x in list(extra_paths[q]):
            for y in extra_paths.get(x, ()):
                if y != q and y not in extra_paths[q]: extra_paths[q].add(y); changed = True
used_new = {}
for rel, d in sorted(res.items()):
    dest = d['dest']
    if dest == 'STAY': continue
    src = dyn/'test'/rel
    t = RW.drop_unused_schema_alias(RW.rewrite(src.read_text()))
    t = REQ.sub('', t)
    m = mod_re.search(t); old = m.group(1)
    nm = newmod(old, dest)
    t = t.replace(old, nm)
    newrel = '/'.join(snake(x) for x in nm.split('.')) + '.exs'
    assert (dest, newrel) not in used_new, (dest, newrel)
    used_new[(dest, newrel)] = rel
    dst = pk/dest/'test'/newrel
    dst.parent.mkdir(parents=True, exist_ok=True)
    t = fix_paths(t, str((src.parent)), str(dst.parent), dest)
    git('mv', str(src), str(dst))
    dst.write_text(t)
    moved.setdefault(dest, []).append([rel, 'test/' + newrel])
    for x in link_need(t): link_dirs.setdefault(dest, set()).add(x)
    if 'fixtures/equivalence' in t:
        fx = dyn/'test/fixtures/equivalence'
        for c in sorted(set(re.findall(r'"([a-z0-9_]+\.v\d+)"', t))):
            for f in sorted(fx.glob(c + '.*')):
                (pk/dest/'test/fixtures/equivalence').mkdir(parents=True, exist_ok=True)
                git('mv', str(f), str(pk/dest/'test/fixtures/equivalence'/f.name))
    for q in d['needed']:
        if q != dest and q not in clos[dest] and (q in devonly or dest == 'orbital_bench'): dev_deps.setdefault(dest, set()).add(q)
        # supports a test uses via other placed supports
    for s in d['support']:
        if s in place:
            for x in link_need(text_cache := (pk/place[s]/s).read_text()): link_dirs.setdefault(dest, set()).add(x)
# supports' own fixture links for receivers of nested supports
for s, d in place.items():
    t = (pk/d/s).read_text()
    for u in users[s]:
        tgt = TOP if u == 'STAY' else u
        for x in link_need(t): link_dirs.setdefault(tgt, set()).add(x)
# ---- mix.exs
def edit_mix(p):
    f = pk/p/'mix.exs'; t = f.read_text()
    paths = ['"lib"', '"test/support"'] + sorted('Path.expand("../%s/test/support", __DIR__)' % x for x in extra_paths.get(p, ()))
    m = re.search(r'  defp elixirc_paths\(:test\),(?:\n    do: \[.*?\n    \]|\s*do: \[[^\n]*\])\n', t, re.S)
    if m:
        old = re.findall(r'Path\.expand\("\.\./[^"]+", __DIR__\)', m.group(0))
        allp = ['"lib"', '"test/support"'] + sorted(set(old) | {'Path.expand("../%s/test/support", __DIR__)' % x for x in extra_paths.get(p, ())})
        new = '  defp elixirc_paths(:test),\n    do: [\n      ' + ',\n      '.join(allp) + '\n    ]\n'
        t = t.replace(m.group(0), new)
    elif 'elixirc_paths(' not in t:
        t = t.replace('      elixir: "~> 1.19",\n', '      elixir: "~> 1.19",\n      elixirc_paths: elixirc_paths(Mix.env()),\n', 1)
        allp = ['"lib"', '"test/support"'] + sorted('Path.expand("../%s/test/support", __DIR__)' % x for x in extra_paths.get(p, ()))
        t = t.rstrip()[:-3].rstrip() + '\n\n  defp elixirc_paths(:test),\n    do: [\n      ' + ',\n      '.join(allp) + '\n    ]\n\n  defp elixirc_paths(_env), do: ["lib"]\nend\n'
    for dd in sorted(dev_deps.get(p, ())):
        if '{:%s,' % dd in t: continue
        line = '      {:%s, path: "../%s", only: :test},\n' % (dd, dd)
        lines = t.split('\n')
        idx = [i for i, l in enumerate(lines) if re.match(r'      \{:orbital_\w+,', l) and not l.strip().startswith('{:orbital_workspace_tools')]
        pos = next((i for i in idx if re.match(r'      \{:(\w+)', lines[i]).group(1) > dd), None)
        if pos is None: pos = idx[-1] + 1
        lines.insert(pos, line.rstrip('\n'))
        t = '\n'.join(lines)
    f.write_text(t)
for p in sorted(set(extra_paths) | set(dev_deps) | set(moved)):
    edit_mix(p)
# ---- fixture links
for p, dirs in sorted(link_dirs.items()):
    if p == TOP: continue
    for dname in sorted(dirs):
        lp = pk/p/dname
        if not lp.exists() and not lp.is_symlink():
            os.symlink('../orbital_fixtures/' + dname, lp)
            git('add', str(lp))
json.dump({'moved': moved, 'support': place, 'links': {k: sorted(v) for k, v in link_dirs.items()},
           'extra_paths': {k: sorted(v) for k, v in extra_paths.items()}, 'dev_deps': {k: sorted(v) for k, v in dev_deps.items()}},
          open(root/'refactor/scripts/P5l/moved.json', 'w'), indent=1)
print({p: len(v) for p, v in moved.items()}, 'support', len(place))
