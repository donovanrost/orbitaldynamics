#!/usr/bin/env python3 -I
"""G4b2: replace OrbitalDynamics.FacadeCompat.<fn>(...) in the listed test files with package API calls.

Usage: retarget.py <file>...   (paths relative to packages/orbital_dynamics, or absolute). Idempotent.
Unresolved sites are reported and left untouched.
"""
import sys, re, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import callsites as cs, rules
root = pathlib.Path(__file__).resolve().parents[3]
direct = {}
for f, a, m, tf, ta in re.findall(r'\{:(\w+), (\d+)\} =>\s*\{([\w.]+), :(\w+), (\d+)\}',
                                  (root/'refactor/analysis/G4a_facade_removed.exs').read_text()):
    direct[(f, int(a))] = ('fwd', m, tf, '')

def resolve(name, arity):
    if (name, arity) in direct: return direct[(name, arity)]
    if arity is None: return ('MANUAL', 'no arity')
    return rules.rule(name, arity)

def rewrite(text, label):
    out = text; unresolved = []
    for st in reversed(list(cs.sites(text))):
        start, e, name, arity, piped, kind, close = st
        r = resolve(name, arity)
        line = text[:start].count('\n') + 1
        if r[0] == 'fwd':
            _, mod, fun, suffix = r
            if kind == 'capture' and suffix:
                unresolved.append((line, name, arity, 'capture with suffix')); continue
            if kind == 'call' and suffix:
                out = out[:close] + suffix + out[close:]
            out = out[:start] + f'{mod}.{fun}' + out[e:]
        elif r[0] == 'pipe_from_map' and kind == 'call':
            _, mod, fun, _s = r
            if piped:
                out = out[:start] + f'Orbital.Activity.from_map!() |> {mod}.{fun}' + out[e:]
            else:
                spans = cs.split_args(text, e, close)
                a, b = spans[0]
                first = text[a:b].strip()
                out = out[:a] + f'Orbital.Activity.from_map!({first})' + out[b:]
                out = out[:start] + f'{mod}.{fun}' + out[e:]
        else:
            unresolved.append((line, name, arity, str(r)))
    for u in unresolved: print(f'UNRESOLVED {label}:{u[0]} {u[1]}/{u[2]} {u[3]}')
    return out

if __name__ == '__main__':
    n = 0
    for arg in sys.argv[1:]:
        f = pathlib.Path(arg)
        if not f.is_absolute(): f = root/'packages/orbital_dynamics'/arg
        t = f.read_text(); o = rewrite(t, f.name)
        if o != t: f.write_text(o); n += 1
    print('files rewritten:', n)
