import re, sys, glob, collections
sys.path.insert(0, ".")
from elixir_map import *
base = "../../../packages/orbital_dynamics/lib/orbital_dynamics/cadence_import/"
other = collections.Counter()
for f in sorted(glob.glob(base + "*manifest_row.ex")):
    src = open(f).read()
    m = re.search(r"\n    %\{\n", src)
    s = m.start() + 6
    e = find_matching(src, s)
    es = entries(src[s + 1 : e])
    pt = 0
    odd = []
    for k, v in es:
        if k and v == 'row["%s"]' % k: pt += 1
        else: odd.append((k, v))
    print(f.split("/")[-1], "entries", len(es), "pass", pt, "odd", len(odd))
    for k, v in odd:
        if "-v" in sys.argv: print("    ", k, "=>", v[:110])
