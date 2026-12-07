#!/usr/bin/env python3
"""P5d: rough duplication estimate. Lines (stripped, >12 chars, not comments/docs/`end`) occurring verbatim in
>=3 distinct files, and the same for 2 files. Also per-role file/line counts inside families/.
usage: dup_estimate.py LIB_DIR"""
import sys, os, re, collections
lib = sys.argv[1]
occ = collections.defaultdict(set); tot = collections.Counter(); per = {}
for r, _, fs in os.walk(lib):
    for f in fs:
        if not f.endswith('.ex'): continue
        p = os.path.join(r, f); rel = os.path.relpath(p, lib)
        src = open(p).read()
        src = re.sub(r'@(module)?doc\s+"""[\s\S]*?"""', '', src)
        ls = []
        for l in src.split('\n'):
            s = l.strip()
            if len(s) > 12 and not s.startswith('#') and s != 'end':
                ls.append(s); occ[s].add(rel)
        per[rel] = ls
total = sum(len(v) for v in per.values())
def dup(k): return sum(1 for rel, ls in per.items() for s in ls if len(occ[s]) >= k)
print('non-trivial lines', total)
print('lines whose text appears in >=2 files', dup(2), '=%.0f%%' % (100*dup(2)/total))
print('lines whose text appears in >=3 files', dup(3), '=%.0f%%' % (100*dup(3)/total))
print('lines whose text appears in >=5 files', dup(5), '=%.0f%%' % (100*dup(5)/total))
# families role grid
roles = collections.defaultdict(lambda: [0, 0])
fam = set()
for rel in per:
    m = re.match(r'orbital/campaign_evidence/families/([^/]+)/(.+)\.ex$', rel)
    if m:
        fam.add(m.group(1)); n = m.group(2).split('/')[-1]
        roles[n][0] += 1; roles[n][1] += len(open(os.path.join(lib, rel)).read().split('\n'))
print('families', len(fam))
for n, (c, l) in sorted(roles.items(), key=lambda x: -x[1][1])[:25]: print(f'  role {n}: {c} files {l} lines')
