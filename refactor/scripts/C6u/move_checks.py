#!/usr/bin/env python3
"""Move a single-spec hand validator beside its spec as `<Spec>.Checks`, rewriting every consumer.

usage: move_checks.py <old_module> <spec_file>
       move_checks.py <old_module> <new_module> <dest_file>   (family module shared by several specs)
git mv old -> <spec_dir>/<spec_basename>_checks.ex (checks.ex when the spec dir holds one spec),
renames the module, retargets calls in the spec and in every other lib/test file
(fully qualified references, alias lines and alias-group entries).
"""
import glob, re, subprocess, sys, os

def main(old, spec_file, new_mod=None, dest=None):
    files = glob.glob('packages/*/lib/**/*.ex', recursive=True) + glob.glob('packages/*/test/**/*.ex*', recursive=True)
    old_file = next(f for f in files if re.search(r'defmodule %s do' % re.escape(old), open(f).read()))
    if new_mod is None:
        spec_src = open(spec_file).read()
        spec_mod = re.search(r'defmodule ([A-Za-z0-9_.]+) do', spec_src).group(1)
        new_mod = spec_mod + '.Checks'
        base = os.path.basename(spec_file)[:-3]
        dest = os.path.join(os.path.dirname(spec_file), (base[:-5] if base.endswith('_spec') else base) + '_checks.ex')
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    subprocess.check_call(['git', 'mv', old_file, dest])
    short = old.split('.')[-1]
    prefix = old[: -len(short) - 1]
    for f in files:
        f2 = dest if f == old_file else f
        t = open(f2).read()
        o = t
        if f2 == dest:
            t = t.replace('defmodule %s do' % old, 'defmodule %s do' % new_mod, 1)
        t = t.replace(old, new_mod)
        if f2 != dest and re.search(r'\b%s\b' % short, t):
            # alias lines / group entries, then bare short-name uses
            t = re.sub(r'^[ \t]*alias %s\n' % re.escape(new_mod), '', t, flags=re.M)
            t = re.sub(r'(alias %s\.\{[^}]*?)\b%s\b,?\s*' % (re.escape(prefix), short), r'\1', t)
            t = re.sub(r'(?<![\w.])%s\.' % short, new_mod + '.', t)
            t = re.sub(r',\s*\}', '}', t)
        if t != o:
            open(f2, 'w').write(t)
    print(old, '->', new_mod, dest)

if len(sys.argv) == 4:
    main(sys.argv[1], None, sys.argv[2], sys.argv[3])
else:
    main(sys.argv[1], sys.argv[2])
