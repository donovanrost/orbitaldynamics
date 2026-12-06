#!/usr/bin/env python3 -I
"""G4b3: move tests that fail in their new package because they validate contracts only the central
dynamics catalogue registers (Catalog.validate unknown/uninferable contract) back to orbital_dynamics.
Input: mix test outputs /tmp/g4b3_<pkg>.out. Tests with failures that do not call Catalog.validate are listed."""
import re, pathlib, subprocess, sys, collections
root = pathlib.Path(__file__).resolve().parents[3]; pk = root/'packages'
back = collections.defaultdict(list); other = []
for n in sys.argv[1:]:
    t = open(f'/tmp/g4b3_{n}.out').read()
    files = set()
    for b in re.split(r'\n\s+\d+\) test ', t)[1:]:
        m = re.search(r'\n\s+(test/\S+\.exs):\d+\n', b)
        if m: files.add(m.group(1))
    for f in sorted(files):
        p = pk/f'orbital_{n}'/f
        if 'Orbital.Artifact.Catalog.validate' in p.read_text():
            dst = pk/'orbital_dynamics'/f
            dst.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run(['git','-C',str(root),'mv',str(p),str(dst)],check=True)
            back[n].append(f)
        else: other.append((n, f))
    rf = root/f'refactor/renames/orbital_{n}.exs'
    txt = rf.read_text()
    for f in back[n]:
        mods = re.findall(r'^defmodule\s+([\w.]+)', (pk/'orbital_dynamics'/f).read_text(), re.M)
        for m in mods:
            txt = re.sub(r'^  \{"' + re.escape(m) + r'", "[^"]*"\},?\n', '', txt, flags=re.M)
    txt = re.sub(r',\n\]', '\n]', txt)
    rf.write_text(txt)
print({k: len(v) for k, v in back.items()}); print('OTHER', other)
