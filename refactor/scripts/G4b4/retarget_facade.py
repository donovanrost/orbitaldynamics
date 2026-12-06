#!/usr/bin/env python3 -I
"""G4b4: rewrite remaining OrbitalDynamics.FacadeCompat calls (tests and test support) to package
APIs using the G4b3 rewrite rules; print the functions that need a manual rewrite."""
import pathlib, subprocess, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import rewrite as RW
root = pathlib.Path(__file__).resolve().parents[3]
files = subprocess.run(['grep','-rl','FacadeCompat',str(root/'packages')],capture_output=True,text=True).stdout.split()
for f in files:
    p = pathlib.Path(f)
    if '_build' in f or p.name == 'facade_compat.ex': continue
    s = p.read_text(); new, manual = RW.rewrite(s); new = RW.drop_unused_schema_alias(new)
    if new != s: p.write_text(new)
    if manual: print(p.relative_to(root), manual)
