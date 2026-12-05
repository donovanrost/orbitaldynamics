"""Turn manifest_router.ex's 179 route/4 clauses into a rule table (run once)."""
import re, sys
path = sys.argv[1]
s = open(path).read()
cl = re.split(r'\n  def route\(', s)[1:]
rules = []
atoms = []
for c in cl:
    c1 = re.sub(r'\s+', ' ', c).strip()
    m = re.match(r'(%\{.*?\}(?: = \w+)?)(?:\}\)?)?, (?:_?opts), (?:_?dispatch|dispatch), _?unsupported \)', c1)
    m = re.match(r'(.*?)(?: = \w+)?, _?opts, _?dispatch, _?unsupported ?\)(.*)', c1)
    if not m or not m.group(1).startswith('%{'):
        continue
    pat, rest = m.group(1), m.group(2)
    fm = re.search(r':(from_\w+)', rest)
    fun = fm.group(1) if fm else None
    bare = 'is_map_key' in rest
    if pat.startswith('%{"'):
        rules.append((pat, fun, bare))
    else:
        atoms.append((pat, fun, bare))
rules=[r for r in rules if r[1]]
atoms=[r for r in atoms if r[1]]
assert len(rules)==len(atoms)
sa = [r[1] for r in rules if r[1]]
aa = [r[1] for r in atoms if r[1]]
assert sa == aa, (sa, aa)
out = []
for pat, fun, bare in rules:
    pat = re.sub(r'%\{\}', ':map', pat)
    if fun is None:
        continue
    out.append(f'    {{{pat}, :{fun}, {"true" if bare else "false"}}},')
print('\n'.join(out))
