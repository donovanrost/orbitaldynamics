#!/usr/bin/env python3 -I
"""G4b1: rewrite OrbitalDynamics.FacadeCompat.foo(args) -> Module.foo(args) in the G4b1 test files.

Uses refactor/analysis/G4a_facade_removed.exs ({fun, arity} => {Module, fun, arity}); arity is taken
from the call site (+1 when piped). Non-direct functions are printed for manual handling.
Idempotent. Input: refactor/scripts/G4b1/mine_files.txt (paths relative to packages/orbital_dynamics).
"""
import re, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
direct = {}
for m in re.finditer(r'\{:(\w+[!?]?), (\d+)\} => \{([\w.]+), :(\w+[!?]?), (\d+)\}',
                     (root/'refactor/analysis/G4a_facade_removed.exs').read_text()):
    direct[(m.group(1), int(m.group(2)))] = (m.group(3), m.group(4))
def arity(text, i):  # i: index just after '('
    depth = 1; n = 0; has = False; j = i
    pairs = {'(': ')', '[': ']', '{': '}'}
    stack = []
    in_str = None
    kw = False; start = j
    while j < len(text):
        c = text[j]
        if in_str:
            if c == '\\': j += 2; continue
            if c == in_str: in_str = None
        elif c == '"': in_str = '"'
        elif j == start and re.match(r'\s*[a-z_]\w*:\s', text[j:j+60]): kw = True; has = True
        elif c in '([{': depth += 1; has = True
        elif c in ')]}':
            depth -= 1
            if depth == 0: return (n + 1) if has else 0
        elif c == ',' and depth == 1:
            if not kw:
                n += 1
                if re.match(r'\s*[a-z_]\w*:\s', text[j+1:j+60]): kw = True
        elif not c.isspace(): has = True
        j += 1
    raise ValueError('unbalanced')
pat = re.compile(r'(\|>\s*)?OrbitalDynamics\.FacadeCompat\.(\w+[!?]?)\(')
for rel in (root/'refactor/scripts/G4b1/mine_files.txt').read_text().split():
    f = root/'packages/orbital_dynamics'/rel
    t = f.read_text(); out = []; last = 0
    for m in pat.finditer(t):
        a = arity(t, m.end()) + (1 if m.group(1) else 0)
        tgt = direct.get((m.group(2), a))
        if not tgt:
            print('MANUAL', rel, m.group(2), a); continue
        out.append(t[last:m.start()]); out.append((m.group(1) or '') + f'{tgt[0]}.{tgt[1]}('); last = m.end()
    out.append(t[last:])
    n = ''.join(out)
    if n != t: f.write_text(n); print('rewrote', rel)
