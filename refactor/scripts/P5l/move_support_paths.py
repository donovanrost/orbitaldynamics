#!/usr/bin/env python3 -I
"""P5l item 2 (after `mix orbital.rename --map refactor/renames/p5l_test_support.exs`): move each
renamed test-support file to the path its new module name implies
(test/support/validation/x.ex -> test/support/orbital/<pkg>/validation/x.ex)."""
import re, pathlib, subprocess
root = pathlib.Path(__file__).resolve().parents[3]
for f in sorted((root/'packages').glob('*/test/support/**/*.ex')):
    pkg = f.relative_to(root/'packages').parts[0]
    if pkg == 'orbital_dynamics': continue
    m = re.search(r'^defmodule (Orbital\.\w+\.Validation[\w.]*)', f.read_text(), re.M)
    if not m: continue
    segs = [re.sub(r'(?<!^)(?=[A-Z])', '_', s).lower() for s in m.group(1).split('.')]
    dest = root/'packages'/pkg/'test/support'/('/'.join(segs) + '.ex')
    if dest == f: continue
    dest.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['git', '-C', str(root), 'mv', str(f), str(dest)], check=True)
