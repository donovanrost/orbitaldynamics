#!/usr/bin/env python3 -I
"""C5f: remove the C5f artifacts' registry entries and validate_contract clauses from the
orbital_dynamics registry modules; registry modules left without entries are deleted."""
import re, os, sys, subprocess
D = "packages/orbital_dynamics/lib/orbital_dynamics/contracts/"
mine = {l.split("\t")[1] for l in open("refactor/analysis/c5_batches.txt") if l.startswith("C5f")}
deleted = []
for fn in sorted(os.listdir(D)):
    if not fn.endswith("_registry_contracts.ex"): continue
    p = D + fn; t = open(p).read()
    names = set(re.findall(r'^      "([a-z_]+\.v\d)" => %\{', t, re.M)) & mine
    if not names: continue
    # entries
    m = re.search(r"(  def contracts do\n    %\{\n)(.*?)(\n    \}\n  end\n)", t, re.S)
    entries = re.split(r"(?<=\n      \}),\n(?=      \")", m.group(2))
    keep = [e for e in entries if re.match(r'      "([a-z_]+\.v\d)"', e).group(1) not in mine]
    # clauses
    rest = t[m.end():]
    clauses = re.split(r"\n(?=  def validate_contract\()", rest)
    head, cl = clauses[0], clauses[1:]
    cl2 = []
    for c in cl:
        n = re.match(r'  def validate_contract\("([^"]+)"', c).group(1)
        if n not in mine: cl2.append(c)
    if not keep:
        subprocess.run(["git", "rm", "-q", p], check=True); deleted.append(fn); continue
    new = t[:m.start()] + m.group(1) + ",\n".join(keep) + m.group(3) + head + ("\n" + "\n".join(c if c.endswith("\n") else c for c in cl2) if cl2 else "")
    new = new.rstrip() + "\n"
    if not new.rstrip().endswith("end\nend") and not new.rstrip().endswith("end"): print("check", fn)
    if cl2 and not re.search(r"\nend\n$", new): new += "end\n"
    open(p, "w").write(new)
    print("cut", fn, sorted(names))
print("deleted", deleted)
