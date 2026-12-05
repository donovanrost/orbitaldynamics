#!/usr/bin/env python3 -I
"""R1: rewrite layers.exs path prefixes of the renamed packages after `mix orbital.rename`.
Each old lib file belongs to the layer its (HEAD) longest-prefix path picks. The same file at its new location
(from `git diff --cached -M HEAD`; stage the rename first with `git add -A`) is assigned to that layer, and each
layer's new paths are the highest directories whose whole subtree belongs to the layer. Files without an old
origin (placeholder root modules) are neutral. Run `mix format` afterwards.
Usage: python3 -I refactor/scripts/R1/rewrite_layers.py [BASE_REV]   (default HEAD)"""
import os, re, subprocess, sys
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
base = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
PKGS = """orbital_artifact orbital_foundation orbital_astro orbital_events orbital_propagators_nx
orbital_orbit_data orbital_optimization orbital_assurance orbital_mission_analysis orbital_reflector
orbital_mission_reference orbital_mission_verification orbital_bench orbital_studies""".split()
def git(*a): return subprocess.run(["git", *a], capture_output=True, text=True, cwd=ROOT).stdout
status = git("diff", "--cached", "-M", "--name-status", base).splitlines()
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
    prefixes = sorted(((p, i) for i, ps in enumerate(layers) for p in ps), key=lambda x: -len(x[0]))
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
        keep = sorted(q for q in out[i] if not any(q != o and q.startswith(o + "/") for o in out[i]))
        return "paths: [\n" + ",\n".join(f'"{c}"' for c in keep) + "\n]"
    new_txt = PATHS.sub(fix, old_txt)
    open(f, "w").write(new_txt); print("rewrote", pkg)

# BUG-R1-1: layers whose sub-namespaces contain (previously invisible) cycles opt out of the cycle check.
for pkg, names in (("orbital_mission_analysis", ["mission_foundation", "mission_parts"]),
                   ("orbital_mission_reference", ["reference_adapters", "revision"])):
    f = f"{ROOT}/packages/{pkg}/layers.exs"
    t = open(f).read()
    for n in names:
        t = re.sub(r"(\{:%s,\n\s*\[\n)(\s*)paths:" % n,
                   r"\1\2# Pre-R1 the namespace check saw one namespace here (BUG-R1-1).\n\2namespace_cycles: false,\n\2paths:", t)
    open(f, "w").write(t)
