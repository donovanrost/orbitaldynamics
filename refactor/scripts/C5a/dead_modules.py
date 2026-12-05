#!/usr/bin/env python3 -I
"""Lists modules under orbital_dynamics lib schema/ and contracts/ that nothing else mentions.

A module counts as mentioned when its full name or (for alias groups and `alias A.B` uses) its last
segment appears in another file. Run from packages/.
"""
import os, re, subprocess
from collections import Counter

files = [f for f in subprocess.run(
    ["git", "ls-files", "-c", "-o", "--exclude-standard", "orbital_dynamics", "orbital_planning/lib",
     "orbital_studies", "orbital_astro", "orbital_assurance", "orbital_optimization", "../tools", "../apps"],
    capture_output=True, text=True).stdout.split() if f.endswith((".ex", ".exs")) and os.path.exists(f)]
src = {f: open(f).read() for f in files}
tok = re.compile(r"[A-Z][A-Za-z0-9_]*(?:\.[A-Z][A-Za-z0-9_]*)*")
refs = {}      # token -> set(files)
for f, t in src.items():
    for m in set(tok.findall(t)):
        refs.setdefault(m, set()).add(f)
mods = {}
for f, t in src.items():
    if f.startswith("orbital_dynamics/lib") and ("/schema/" in f or "/contracts/" in f):
        for m in re.findall(r"^defmodule ([\w.]+) do", t, re.M):
            mods[m] = f
for m, f in sorted(mods.items()):
    short = m.split(".")[-1]
    full_users = refs.get(m, set()) - {f}
    short_users = refs.get(short, set()) - {f}
    # a module aliased as {A, B} group appears as its short name in other files
    if not full_users and not short_users:
        print(m, f)
