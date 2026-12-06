#!/usr/bin/env python3 -I
"""R2: rewrite layers.exs path prefixes of the renamed packages after `mix orbital.rename`.
Each old lib file belongs to the layer its (HEAD) longest-prefix path picks. The same file at its new location
(from `git diff --cached -M HEAD`; stage the rename first with `git add -A`) is assigned to that layer, and each
layer's new paths are the highest directories whose whole subtree belongs to the layer. Files without an old
origin (placeholder root modules) are neutral. Run `mix format` afterwards.
Usage: python3 -I refactor/scripts/R2/rewrite_layers.py [BASE_REV]   (default HEAD)"""
import os, re, subprocess, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
base = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
PKGS = """orbital_lineage orbital_governance orbital_activity orbital_timeline orbital_link orbital_resources orbital_contacts""".split()
def git(*a): return subprocess.run(["git", *a], capture_output=True, text=True, cwd=ROOT).stdout
status = git("diff", "--cached", "-M10%", "--name-status", base).splitlines()
moves = {}
for line in status:
    p = line.split("\t")
    if p[0].startswith("R"): moves[p[1]] = p[2]
def stem(p, pkg):
    pre = f"packages/{pkg}/lib/"
    return re.sub(r"\.ex$", "", p[len(pre):]) if p.startswith(pre) else None
PATHS = re.compile(r"paths:\s*\[(.*?)\]", re.S)
for pkg in PKGS:
    f = f"{ROOT}/packages/{pkg}/layers.exs"
    old_txt = git("show", f"{base}:packages/{pkg}/layers.exs")
    layers = [re.findall(r'"([^"]+)"', m) for m in PATHS.findall(old_txt)]
    prefixes = sorted(((p, i) for i, ps in enumerate(layers) for p in ps), key=lambda x: (-len(x[0]), x[1]))  # ties: the first layer wins (as the checker does)
    def rank(s):
        for p, i in prefixes:
            if s == p or s.startswith(p + "/"): return i
    new_of = {}  # new stem -> layer
    for o, n in moves.items():
        so, sn = stem(o, pkg), stem(n, pkg)
        if so is None or sn is None: continue
        r = rank(so)
        if r is not None: new_of[sn] = r
    # all new lib stems in package (neutral = no old origin)
    allnew = [stem(x, pkg) for x in git("ls-files", f"packages/{pkg}/lib").splitlines()]
    allnew = [s for s in allnew if s]
    # unmoved files keep their old stem; assign by old rank
    at_base = {stem(x, pkg) for x in git("ls-tree", "-r", "--name-only", base, f"packages/{pkg}/lib").splitlines()}
    for s in allnew:
        if s not in new_of and s in at_base and not re.fullmatch(r"orbital/\w+", s):
            r = rank(s)
            if r is not None: new_of[s] = r
    def subtree(q): return [s for s in allnew if s == q or s.startswith(q + "/")]
    out = [set() for _ in layers]
    for s, r in new_of.items():
        q = s
        while "/" in q:
            parent = q.rsplit("/", 1)[0]
            if parent in ("orbital", "mix", "orbital_dynamics") and parent != "mix": break
            if all(new_of.get(x, r) == r for x in subtree(parent)): q = parent
            else: break
        out[r].add(q)
    # drop entries covered by another entry of the same layer
    it = iter(range(len(layers)))
    def fix(m):
        i = next(it)
        # an entry is redundant only if no other layer has a longer prefix path between it and its cover
        others = {o for j, os_ in enumerate(out) if j != i for o in os_}
        def redundant(q):
            for o in out[i]:
                if q != o and q.startswith(o + "/") and not any(x.startswith(o + "/") and (q == x or q.startswith(x + "/")) for x in others):
                    return True
            return False
        keep = sorted(q for q in out[i] if not redundant(q))
        return "paths: [\n" + ",\n".join(f'"{c}"' for c in keep) + "\n]"
    new_txt = PATHS.sub(fix, old_txt)
    open(f, "w").write(new_txt); print("rewrote", pkg)

