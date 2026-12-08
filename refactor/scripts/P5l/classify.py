#!/usr/bin/env python3 -I
"""P5a: classify every orbital_dynamics test (and support file) by the lowest package that can host it.

Needs of a test = packages owning the modules it references (alias/import/use resolved), the support
modules' needs, the owners of every `"name.vN"` contract literal and of every contract embedded in a
fixture file it reads (refactor/analysis/P5h_contract_owners.tsv, from the live catalogue), and the
owners of the mix tasks it runs by name. A host D is valid when every needed package is D or in D's
(test) dependency closure, or is a dev-only package D may take as a test dep without a cycle.
A test that uses a top-package module (OrbitalDynamics.*, after rewrite.py retargets) stays.
Writes refactor/analysis/P5l_test_classification.txt and refactor/scripts/P5l/classification.json.
"""
import re, pathlib, json, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import rewrite as RW
root = pathlib.Path(__file__).resolve().parents[3]
pk = root/'packages'
pkgs = sorted(p.name for p in pk.iterdir() if (p/'mix.exs').exists())
TOP = 'orbital_dynamics'
dm = re.compile(r'^\s*defmodule\s+([A-Z][\w.]*)', re.M)
mod2pkg, task2pkg = {}, {}
for p in pkgs:
    for f in (pk/p/'lib').rglob('*.ex'):
        for m in dm.findall(f.read_text()):
            mod2pkg.setdefault(m, p)
            if m.startswith('Mix.Tasks.'):
                name = '.'.join(re.sub(r'(?<!^)(?=[A-Z])', '_', seg).lower() for seg in m[len('Mix.Tasks.'):].split('.'))
                task2pkg[name] = p
    if p != TOP and (pk/p/'test/support').exists():
        for f in (pk/p/'test/support').rglob('*.ex'):
            for m in dm.findall(f.read_text()):
                mod2pkg.setdefault(m, p)
mod2pkg['OrbitalDynamics'] = TOP
sup2file = {}
for f in (pk/TOP/'test/support').rglob('*.ex'):
    for m in dm.findall(f.read_text()):
        sup2file[m] = f.relative_to(pk/TOP).as_posix()
for f in (pk/TOP/'test').rglob('*.exs'):
    if not f.name.endswith('_test.exs') and f.name != 'test_helper.exs':
        for m in dm.findall(f.read_text()):
            sup2file[m] = f.relative_to(pk/TOP).as_posix()
# ---- dependency graph (all deps, test-only included) and dev-only packages
deps, devonly = {}, set()
for p in pkgs:
    t = (pk/p/'mix.exs').read_text()
    deps[p] = set(re.findall(r'\{:(orbital_\w+), path:', t)) & set(pkgs)
pk_txt = (root/'packages.exs').read_text()
devonly = set(re.findall(r'\{:(orbital_\w+),\s*dev_only: true', pk_txt))
def closure(p, seen=None):
    seen = seen if seen is not None else set()
    for d in deps.get(p, ()):
        if d not in seen:
            seen.add(d); closure(d, seen)
    return seen
clos = {p: closure(p) for p in pkgs}
def can_host(d, needed):
    if d == TOP or d in devonly or d == 'orbital_fixtures': return False
    for q in needed:
        if q == d or q in clos[d]: continue
        if q in devonly and d not in clos[q]: continue   # becomes a `only: :test` dep
        return False
    return True
def host(needed):
    if 'orbital_bench' in needed: return 'orbital_bench'   # dev-only, may depend on any package
    ok = [d for d in pkgs if can_host(d, needed)]
    if not ok: return None
    return min(ok, key=lambda d: (len(clos[d]), d))
# ---- contract owners
cown = dict(l.split('\t') for l in (root/'refactor/analysis/P5h_contract_owners.tsv').read_text().split('\n') if l)
lit = re.compile(r'"([a-z0-9_]+\.v\d+)"')
def json_contracts(path):
    out = set()
    try: data = json.loads(path.read_text())
    except Exception: return out
    def walk(x):
        if isinstance(x, dict):
            c = x.get('schema_contract')
            if isinstance(c, str): out.add(c)
            for v in x.values(): walk(v)
        elif isinstance(x, list):
            for v in x: walk(v)
    walk(data)
    return out
fx_cache = {}
def fixture_owners(rel):
    if rel not in fx_cache:
        p = pk/'orbital_fixtures'/rel
        fx_cache[rel] = {cown[c] for c in json_contracts(p) if c in cown} if p.is_file() else set()
    return fx_cache[rel]
alias_kw = re.compile(r'^\s*(?:alias|import|use|require)\s+([A-Z]\w*(?:\.[A-Z]\w*)*)(?:\.\{([^}]*)\})?(?:,\s*as:\s*([A-Z]\w*))?', re.M)
tok = re.compile(r'(?<![\w.:])([A-Z]\w*(?:\.[A-Z]\w*)*)')
def resolve(m):
    while m:
        if m in mod2pkg or m in sup2file: return m
        if '.' not in m or m in ('Orbital', 'OrbitalDynamics'): return None
        m = m.rsplit('.', 1)[0]
    return None
fixture_re = re.compile(r'"((?:study_results|studies|schemas)/[^"#{}]*)"')
def analyze(path):
    s = RW.drop_unused_schema_alias(RW.rewrite(path.read_text()))
    s_nc = re.sub(r'#[^\n]*', '', s)
    own = re.search(r'defmodule\s+([A-Z][\w.]*)', s_nc)
    if own: s_nc = s_nc.replace(own.group(1), '_Own')
    s_nc = re.sub(r'defmodule\s+[A-Z][\w.]*', 'defmodule _', s_nc)
    s_nc = re.sub(r'"[^"\n]*"', '""', s_nc)   # string literals are not module references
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
    return refs, s
def classify_file(f):
    refs, s = analyze(f)
    needed, top, sup = set(), [], set()
    for r in refs:
        if r in sup2file: sup.add(sup2file[r]); continue
        p = mod2pkg[r]
        needed.add(p)
        if p == TOP: top.append(r)
    for n in set(lit.findall(s)):
        if n in cown: needed.add(cown[n]); (top.append('contract ' + n) if cown[n] == TOP else None)
    for t in set(re.findall(r'"(orbital[\w]*(?:\.[a-z_0-9]+)+)"', s)):
        if t in task2pkg:
            needed.add(task2pkg[t])
            if task2pkg[t] == TOP: top.append('mix task ' + t)
    fixtures = sorted(set(fixture_re.findall(s)))
    for fx in fixtures:
        if '*' in fx: continue
        needed |= fixture_owners(fx)
    if re.search(r'"study_results"|"schemas"|"studies"', s):
        pass
    golden = bool(re.search(r'json_schema\(', s) and re.search(r'@schemas\b|"schemas/', s))
    other = sorted(set(re.findall(r'"((?:test/fixtures|docs|benchmark_results|priv)/[^"#{}]*)"', s)))
    return dict(needed=needed, top=top, sup=sup, fixtures=fixtures, other=other, text=s, golden=golden)
# ---- support files: needs closure
sup_info = {}
def sup_needs(rel, seen=None):
    if rel in sup_info: return sup_info[rel]
    d = classify_file(pk/TOP/rel)
    needed, top = set(d['needed']), list(d['top'])
    for s2 in d['sup']:
        if s2 == rel: continue
        n2, t2 = sup_needs(s2)
        needed |= n2; top += t2
    sup_info[rel] = (needed, top)
    return sup_info[rel]
for f in (pk/TOP/'test/support').rglob('*.ex'): sup_needs(f.relative_to(pk/TOP).as_posix())
res = {}
for f in sorted((pk/TOP/'test').rglob('*_test.exs')):
    rel = f.relative_to(pk/TOP/'test').as_posix()
    d = classify_file(f)
    needed, top = set(d['needed']), list(d['top'])
    for s2 in d['sup']:
        n2, t2 = sup_needs(s2)
        needed |= n2; top += [f'(support {s2}) ' + t for t in t2]
    needed.discard(TOP)
    if d['golden']: needed.add('orbital_campaign')   # P5l: the generated-id scopes are registered by orbital_campaign
    exs_support = bool(re.search(r'Code\.require_file', d['text']))
    res[rel] = dict(needed=sorted(needed), top=sorted(set(top)), support=sorted(d['sup']), fixtures=d['fixtures'],
                    other=d['other'], require_file=exs_support, dest=None, why='')
# found by running the moved test: needs a package the static scan cannot see
FORCE_STAY = {'orbital_dynamics/validation_facade_test.exs': 'the facade-delegation test of the top package',
    'orbital_dynamics/validation/planning_input_fixture_test.exs': 'fixture lists the whole registry: needs every package catalogue (fails in orbital_campaign, P5h)',
    'mix/tasks/orbital.study.lint_test.exs': 'spans: asserts the supported propagator ids, which include orbital_propagators_nx ids (j2_exla_cpu)'}
for rel, d in res.items():
    needed = set(d['needed'])
    if rel in FORCE_STAY:
        d['dest'] = 'STAY'; d['why'] = FORCE_STAY[rel]
    elif d['top']:
        d['dest'] = 'STAY'; d['why'] = 'top: ' + ','.join(d['top'][:3])
    else:
        h = host(needed) if needed else None
        if h: d['dest'] = h
        elif not needed: d['dest'] = 'STAY'; d['why'] = 'needs no package module'
        else: d['dest'] = 'STAY'; d['why'] = 'spans: ' + ','.join(sorted(needed))
json.dump(res, open(root/'refactor/scripts/P5l/classification.json', 'w'), indent=1, sort_keys=True)
json.dump({k: sorted(v[0]) for k, v in sup_info.items()}, open(root/'refactor/scripts/P5l/support_needs.json', 'w'), indent=1, sort_keys=True)
from collections import Counter
c = Counter(d['dest'] for d in res.values())
lines = [f"{d['dest']}{'('+d['why']+')' if d['why'] else ''}\t{rel}\tneeded={','.join(d['needed'])}\tsupport={','.join(d['support']) or '-'}" for rel, d in sorted(res.items())]
(root/'refactor/analysis/P5l_test_classification.txt').write_text('# P5a test classification (scripts/P5a/classify.py)\n# dest(reason) <tab> file <tab> needed <tab> support\n' + '\n'.join(lines) + '\n')
print(c.most_common())
