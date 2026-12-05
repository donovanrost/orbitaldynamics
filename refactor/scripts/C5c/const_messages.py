"""C5c2: add the old validators' `must match <Family> <field>` const_message to source consts."""
import re, sys
for f in sys.argv[1:]:
    s = open(f).read()
    out, i, n = [], 0, 0
    pat = re.compile(r'const:\s*\{:source,\s*\{OrbitalDynamics\.Communications\.(\w+),\s*:capabilities')
    while True:
        m = pat.search(s, i)
        if not m:
            out.append(s[i:]); break
        # matching close of {:source, ...}
        j = s.index('{:source', m.start()); depth = 0; k = j
        while True:
            c = s[k]
            if c == '{': depth += 1
            elif c == '}':
                depth -= 1
                if depth == 0: break
            k += 1
        end = k + 1
        field = re.findall(r'field\s*\(?\s*:(\w+)', s[:m.start()])[-1]
        tail = s[end:end + 80]
        out.append(s[i:end])
        if field != 'model_limits' and not re.match(r'\s*,\s*const_message', tail):
            out.append(', const_message: "must match %s %s"' % (m.group(1), field.replace('_', ' ')))
            n += 1
        i = end
    open(f, 'w').write(''.join(out)); print(f, n)

# Second pass (C5c2): literal list/map consts get the same message.
import re as _re
def literal_pass(files):
    fam = {'contact_allocation': 'ContactAllocation', 'contact_contention': 'ContactContention', 'link_capacity': 'LinkCapacity'}
    for f in files:
        key = next((v for k, v in fam.items() if '/' + k + '/' in f or f.startswith(k + '/')), None)
        if not key: continue
        s = open(f).read(); out = []; i = 0; n = 0
        pat = _re.compile(r'const:\s*(\[|%\{)')
        while True:
            m = pat.search(s, i)
            if not m: out.append(s[i:]); break
            st = m.end() - (1 if m.group(1) == '[' else 2); depth = 0; k = st; instr = False
            while True:
                c = s[k]
                if instr:
                    if c == '\\': k += 1
                    elif c == '"': instr = False
                elif c == '"': instr = True
                elif c in '[{': depth += 1
                elif c in ']}':
                    depth -= 1
                    if depth == 0: break
                k += 1
            end = k + 1
            field = _re.findall(r'field\s*\(?\s*:(\w+)', s[:m.start()])[-1]
            out.append(s[i:end])
            if field != 'model_limits' and not _re.match(r'\s*,\s*const_message', s[end:end + 60]):
                out.append(', const_message: "must match %s %s"' % (key, field.replace('_', ' '))); n += 1
            i = end
        open(f, 'w').write(''.join(out)); print('literal', f, n)
if __name__ == '__main__' and False:
    pass
