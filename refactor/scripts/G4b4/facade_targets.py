#!/usr/bin/env python3 -I
"""G4b3: derive FacadeCompat function -> (module, fun) for every function whose clauses all forward
their (non-default) arguments unchanged to ONE package function. Superset of the G4a pure map
(it also covers default-arg wrappers). Returns dict name -> (fullmodule, fun) or None."""
import re, pathlib
root = pathlib.Path(__file__).resolve().parents[3]
def load():
    f = root/'packages/orbital_dynamics/test/support/facade_compat.ex'
    if not f.exists(): return {}   # shim deleted by G4b4
    src = f.read_text()
    al = {}
    for base, asn in re.findall(r'^\s*alias\s+([\w.]+)(?:,\s*as:\s*(\w+))?\s*$', src, re.M):
        al[asn or base.split('.')[-1]] = base
    body = src.split('\n', 10)[10]
    blocks = re.split(r'\n(?=  def )', body)
    clauses = {}
    for b in blocks:
        m = re.match(r'  def (\w+[!?]?)(?:\((.*?)\))?(?: when .*?)?(?:,? do:? ?|\s+do\n)', b, re.S)
        if not m:
            m2 = re.match(r'  def (\w+[!?]?)\(', b)
            if m2: clauses.setdefault(m2.group(1), []).append(None)
            continue
        name = m.group(1)
        rest = b[m.end():]
        clauses.setdefault(name, []).append((m.group(2) or '', rest.strip()))
    out = {}
    for name, cl in clauses.items():
        tgt = set(); ok = True
        for c in cl:
            if c is None: ok = False; break
            params, rest = c
            if params.strip() == '' and rest == '':   # header with defaults
                continue
            if rest.endswith('\n  end'): rest = rest[:-6].strip()
            elif rest.endswith(' end'): rest = rest[:-4].strip()
            mm = re.fullmatch(r'([A-Z][\w.]*)\.(\w+[!?]?)\(([^()]*)\)', rest.strip(), re.S)
            if not mm: ok = False; break
            pv = [re.sub(r'\s*\\\\.*', '', p).strip() for p in params.split(',') if p.strip()]
            av = [a.strip() for a in mm.group(3).split(',') if a.strip()]
            if pv != av: ok = False; break
            mod = mm.group(1); head, _, tail = mod.partition('.')
            mod = al.get(head, head) + ('.' + tail if tail else '')
            tgt.add((mod, mm.group(2)))
        out[name] = next(iter(tgt)) if ok and len(tgt) == 1 else None
    return out
if __name__ == '__main__':
    t = load()
    print(len(t), sum(1 for v in t.values() if v))
    for k, v in t.items():
        if v is None: print('MANUAL', k)
