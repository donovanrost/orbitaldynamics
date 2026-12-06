#!/usr/bin/env python3
"""C6u2: replay the node's changes (branch c6u2-old, base 9e7ce5380) onto the re-packaged
integration (G3/G3b moved the campaign/replanning contracts out of orbital_dynamics).
Per file: 3-way merge of (base version, my version, integration version at its new location).
Needs /tmp/c6u2_changes.txt = `git diff --name-status -M BASE c6u2-old` (minus refactor/ notes)."""
import subprocess, os, re, tempfile
BASE, MINE = "9e7ce5380", "c6u2-old"
def sh(*a): return subprocess.run(a, text=True, capture_output=True)
def show(ref, p):
    r = sh("git", "show", f"{ref}:{p}")
    return r.stdout if r.returncode == 0 else None
tracked = sh("git", "ls-files").stdout.split("\n")
def locate(p):
    if p in tracked: return p
    m = re.match(r"packages/[^/]+/(lib/.*|test/.*)", p)
    if not m: return None
    hits = [t for t in tracked if re.match(r"packages/[^/]+/" + re.escape(m.group(1)) + "$", t)]
    return hits[0] if hits else None
SPEC_DIR_PKG = {}
for t in tracked:
    m = re.match(r"(packages/[^/]+)/lib/orbital_dynamics/contracts/(\w+_spec)/", t)
    if m and m.group(1) != "packages/orbital_dynamics": SPEC_DIR_PKG[m.group(2)] = m.group(1)
def target_for_new(p):
    m = re.match(r"packages/orbital_dynamics/lib/orbital_dynamics/contracts/(\w+_spec)/", p)
    if m and m.group(1) in SPEC_DIR_PKG:
        return p.replace("packages/orbital_dynamics", SPEC_DIR_PKG[m.group(1)], 1)
    return p
changes = [l.split("\t") for l in open("/tmp/c6u2_changes.txt").read().strip().split("\n")]
def merge(base, mine, theirs):
    with tempfile.TemporaryDirectory() as d:
        paths = []
        for n, c in (("mine", mine), ("base", base), ("theirs", theirs)):
            f = os.path.join(d, n); open(f, "w").write(c or ""); paths.append(f)
        r = subprocess.run(["git", "merge-file", "-p", *paths], text=True, capture_output=True)
        return r.stdout, r.returncode
conflicts = []
def write(p, c):
    os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w").write(c)
for ch in changes:
    st = ch[0]
    if st[0] == "D":
        t = locate(ch[1])
        if t and os.path.exists(t): sh("git", "rm", "-q", "-f", t)
    elif st[0] == "R":
        old, new = ch[1], ch[2]
        theirs_p = locate(old)
        dest = target_for_new(new)
        if theirs_p:
            out, rc = merge(show(BASE, old), show(MINE, new), open(theirs_p).read())
            sh("git", "rm", "-q", "-f", theirs_p)
        else:
            out, rc = show(MINE, new), 0
        write(dest, out)
        if rc: conflicts.append(dest)
    elif st[0] == "A":
        write(target_for_new(ch[1]), show(MINE, ch[1]))
    else:
        p = ch[1]
        t = locate(p)
        if t is None: print("MISSING", p); continue
        out, rc = merge(show(BASE, p), show(MINE, p), open(t).read())
        write(t, out)
        if rc: conflicts.append(t)
p = "refactor/DECISIONS.md"
out, rc = merge(show(BASE, p), show(MINE, p), open(p).read()); write(p, out)
if rc: conflicts.append(p)
print("conflicts:", conflicts)
