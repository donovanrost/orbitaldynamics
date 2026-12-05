#!/usr/bin/env python3 -I
"""R1: test modules living in package P but renamed into another package's namespace (because they were
named after the code under test) get Orbital.<P>.<tail>. Writes the scratch pass map (current -> final) to the
path given as argv[1] and adds old -> final entries to refactor/renames/<P>.exs (sorted).
Usage: python3 -I refactor/scripts/R1/fix_test_namespaces.py SCRATCH_MAP.exs"""
import re, glob, os, sys, subprocess
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
out = subprocess.run(["python3", "-I", os.path.join(ROOT, "refactor/scripts/R1/check_namespaces.py")], capture_output=True, text=True).stdout
maps = {}
for f in glob.glob(f"{ROOT}/refactor/renames/*.exs"):
    for a, b in re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', open(f).read()):
        maps[b] = a
def old_of(mod):
    parts = mod.split(".")
    for i in range(len(parts), 0, -1):
        pre = ".".join(parts[:i])
        if pre in maps: return maps[pre] + mod[len(pre):]
    raise SystemExit("no old name for " + mod)
scratch, perm = [], {}
for line in out.splitlines():
    pkg, mod, _ = line.split(" ", 2)
    ns = "".join(w.capitalize() for w in pkg.removeprefix("orbital_").split("_"))
    tail = mod.split(".", 2)[2]
    final = f"Orbital.{ns}.{tail}"
    scratch.append((mod, final)); perm.setdefault(pkg, []).append((old_of(mod), final))
open(sys.argv[1], "w").write("[\n" + ",\n".join(f'  {{"{a}", "{b}"}}' for a, b in sorted(scratch)) + "\n]\n")
for pkg, adds in perm.items():
    f = f"{ROOT}/refactor/renames/{pkg}.exs"
    txt = open(f).read(); head = txt[:txt.index("[")]
    entries = sorted(set(re.findall(r'\{\s*"([^"]+)",\s*"([^"]+)"\s*\}', txt) + adds))
    open(f, "w").write(head + "[\n" + ",\n".join(f'  {{"{a}", "{b}"}}' for a, b in entries) + "\n]\n")
print(len(scratch), "modules")
