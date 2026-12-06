#!/usr/bin/env python3 -I
"""G4a: point test callers of removed facade functions at OrbitalDynamics.FacadeCompat.

Reads refactor/scripts/G4a/removed_names.txt (written by facade_split.exs). Idempotent.
"""
import re, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[3]
names = [n for n in (root/'refactor/scripts/G4a/removed_names.txt').read_text().split() if n]
names.sort(key=len, reverse=True)
alt = '|'.join(re.escape(n) for n in names)
pat = re.compile(r'(?<![\w.])OrbitalDynamics\.(' + alt + r')(?![\w])')
changed = 0
for base in ['packages/orbital_dynamics/test']:
    for f in (root/base).rglob('*'):
        if f.suffix not in ('.ex', '.exs') or f.name == 'facade_compat.ex':
            continue
        s = f.read_text()
        n = pat.sub(r'OrbitalDynamics.FacadeCompat.\1', s)
        if n != s:
            f.write_text(n)
            changed += 1
print('files changed:', changed)
